import Foundation
import SQLite3
import Synchronization

/// A SQLite failure: the result code and SQLite's message (never row contents).
struct SQLiteError: Error, Sendable, CustomStringConvertible {
    var code: Int32
    var message: String
    var description: String { "SQLite \(code): \(message)" }

    static let interrupted = SQLiteError(code: SQLITE_INTERRUPT, message: "interrupted")
}

/// Stops a connection from another thread: the statement running ends with `SQLITE_INTERRUPT`
/// (or completes, if it was nearly done), a busy wait ends, a statement that starts anyway is
/// stopped by the progress handler, and `run` and `execute` start nothing more; `transaction`
/// rolls back what isn't committed. Fired by the capture queue when its `SuspensionGuard`
/// assertion expires.
final class SQLiteInterruption: Sendable {
    private struct State: @unchecked Sendable {
        var interrupted = false
        /// The open connection, while there is one.
        var db: OpaquePointer?
    }

    private let state = Mutex(State())

    var isInterrupted: Bool { state.withLock { $0.interrupted } }

    func interrupt() {
        state.withLock { state in
            state.interrupted = true
            // Under the lock, so the connection can't close meanwhile.
            if let db = state.db { sqlite3_interrupt(db) }
        }
    }

    fileprivate func attach(_ db: OpaquePointer?) {
        state.withLock { state in
            state.db = db
            if state.interrupted, let db { sqlite3_interrupt(db) }
        }
    }

    fileprivate func detach() { state.withLock { $0.db = nil } }
}

/// One connection to a SQLite file, used for one operation and then closed. The capture queue
/// lives in the App Group container, shared with the extensions, and iOS kills a suspended
/// process that still holds a lock on a file there (`0xdead10cc`). Opening per operation, with
/// the default rollback journal, means no lock outlives a call; it doesn't stop iOS suspending the
/// process during one. That's `SuspensionGuard`'s job: the queue holds an assertion for each call,
/// and when it expires it `interrupt`s the connection, which stops it promptly and lets go of
/// its lock.
final class SQLiteConnection {
    /// Another process (the share extension, an App Intent) writing is waited for in steps of
    /// 10 ms, for at most 5 s.
    private static let busyStep: useconds_t = 10_000
    private static let busyAttempts: Int32 = 500

    private var db: OpaquePointer?
    let interruption: SQLiteInterruption

    /// Fails at once if `interruption` already fired.
    init(path: String, interruption: SQLiteInterruption = SQLiteInterruption()) throws(SQLiteError) {
        self.interruption = interruption
        guard !interruption.isInterrupted else { throw .interrupted }
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let result = sqlite3_open_v2(path, &db, flags, nil)
        guard result == SQLITE_OK else {
            let error = SQLiteError(code: result, message: db.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed")
            sqlite3_close(db)
            db = nil
            throw error
        }
        // Another process may be writing: wait for it, but stop waiting when interrupted
        // (`sqlite3_interrupt` doesn't cut a busy wait short).
        sqlite3_busy_handler(db, { context, attempts in
            guard let context else { return 0 }
            let interruption = Unmanaged<SQLiteInterruption>.fromOpaque(context).takeUnretainedValue()
            guard !interruption.isInterrupted, attempts < SQLiteConnection.busyAttempts else { return 0 }
            usleep(SQLiteConnection.busyStep)
            return 1
        }, Unmanaged.passUnretained(interruption).toOpaque())
        // `sqlite3_interrupt` misses a statement that starts after it while none is running (one
        // that passed `run`'s check just before the interruption): this stops that one too, at
        // its first jump, right after it takes its lock.
        sqlite3_progress_handler(db, 16, { context in
            guard let context else { return 0 }
            return Unmanaged<SQLiteInterruption>.fromOpaque(context).takeUnretainedValue().isInterrupted ? 1 : 0
        }, Unmanaged.passUnretained(interruption).toOpaque())
        interruption.attach(db)
    }

    deinit {
        // Detached first, so an interruption never reaches a closed connection.
        interruption.detach()
        sqlite3_close(db)
    }

    func execute(_ sql: String) throws(SQLiteError) {
        guard !interruption.isInterrupted else { throw .interrupted }
        try exec(sql)
    }

    private func exec(_ sql: String) throws(SQLiteError) {
        let result = sqlite3_exec(db, sql, nil, nil, nil)
        guard result == SQLITE_OK else { throw error(result) }
    }

    /// Runs `body` in a `BEGIN IMMEDIATE` transaction, so a count and an insert are atomic across
    /// processes.
    func transaction<T>(_ body: () throws(SQLiteError) -> T) throws(SQLiteError) -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let value = try body()
            try execute("COMMIT")
            return value
        } catch {
            // Even once interrupted: SQLite may have rolled back already, but if not, this lets go
            // of the lock now rather than when the connection closes.
            try? exec("ROLLBACK")
            throw error
        }
    }

    /// Runs a statement with `bindings`, calling `row` for each result row.
    func run(_ sql: String, _ bindings: [SQLiteValue] = [], row: ((SQLiteRow) -> Void)? = nil) throws(SQLiteError) {
        guard !interruption.isInterrupted else { throw .interrupted }
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        guard prepared == SQLITE_OK else { throw error(prepared) }
        defer { sqlite3_finalize(statement) }
        for (index, value) in bindings.enumerated() {
            let position = Int32(index + 1)
            let bound: Int32 = switch value {
            case .null: sqlite3_bind_null(statement, position)
            case let .int(int): sqlite3_bind_int64(statement, position, int)
            case let .double(double): sqlite3_bind_double(statement, position, double)
            // By length, not up to a NUL: a capture may hold one, and is stored whole.
            case let .text(text): text.utf8CString.withUnsafeBufferPointer {
                sqlite3_bind_text64(statement, position, $0.baseAddress, UInt64($0.count - 1), Self.transient, UInt8(SQLITE_UTF8))
            }
            }
            guard bound == SQLITE_OK else { throw error(bound) }
        }
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { return }
            guard step == SQLITE_ROW else { throw error(step) }
            row?(SQLiteRow(statement: statement))
        }
    }

    func scalar(_ sql: String, _ bindings: [SQLiteValue] = []) throws(SQLiteError) -> Int64 {
        var value: Int64 = 0
        try run(sql, bindings) { value = $0.int(0) }
        return value
    }

    /// Rows changed by the last statement.
    var changes: Int { Int(sqlite3_changes(db)) }

    private func error(_ code: Int32) -> SQLiteError {
        SQLiteError(code: code, message: db.map { String(cString: sqlite3_errmsg($0)) } ?? "")
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
}

enum SQLiteValue {
    case null
    case int(Int64)
    case double(Double)
    case text(String)

    init(_ text: String?) { self = text.map(SQLiteValue.text) ?? .null }
    init(_ date: Date?) { self = date.map { .double($0.timeIntervalSince1970) } ?? .null }
}

/// The current row of a running statement.
struct SQLiteRow {
    let statement: OpaquePointer?

    func isNull(_ column: Int32) -> Bool { sqlite3_column_type(statement, column) == SQLITE_NULL }
    func int(_ column: Int32) -> Int64 { sqlite3_column_int64(statement, column) }
    func double(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
    /// The whole value, embedded NULs included (`String(cString:)` would stop at the first).
    func text(_ column: Int32) -> String? {
        guard let pointer = sqlite3_column_text(statement, column) else { return nil }
        let count = Int(sqlite3_column_bytes(statement, column))
        return String(decoding: UnsafeBufferPointer(start: pointer, count: count), as: UTF8.self)
    }
    func date(_ column: Int32) -> Date? { isNull(column) ? nil : Date(timeIntervalSince1970: double(column)) }
}
