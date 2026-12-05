import Foundation
import FunesProtocol
import Testing
@testable import FunesPhone

/// Plays the system's part in `performExpiringActivity`: calls the block on another queue, and
/// can expire the assertion it granted.
final class FakeAssertion: @unchecked Sendable {
    enum Answer { case grant, refuse, never }

    private let lock = NSLock()
    private let answer: Answer
    private var block: (@Sendable (Bool) -> Void)?
    private var holding = false
    /// Signalled each time the guard asks, once the block is in hand.
    private let asked = DispatchSemaphore(value: 0)
    /// Signalled when the granted call returns, i.e. when the assertion is let go.
    let released = DispatchSemaphore(value: 0)

    init(_ answer: Answer) { self.answer = answer }

    /// The assertion is held right now.
    var isHeld: Bool { lock.withLock { holding } }

    var suspension: SuspensionGuard { suspension() }

    func suspension(grantTimeout: DispatchTimeInterval = .seconds(5)) -> SuspensionGuard {
        SuspensionGuard(assertion: { _, block in self.ask(block) }, grantTimeout: grantTimeout)
    }

    private func ask(_ block: @escaping @Sendable (Bool) -> Void) {
        lock.withLock { self.block = block }
        asked.signal()
        switch answer {
        case .grant:
            DispatchQueue.global().async {
                self.lock.withLock { self.holding = true }
                block(false)
                self.lock.withLock { self.holding = false }
                self.released.signal()
            }
        case .refuse: DispatchQueue.global().async { block(true) }
        case .never: break
        }
    }

    /// Grants now, after `never`; returns once the granted call does.
    func grantLate() {
        let block = lock.withLock { self.block }
        block?(false)
    }

    /// The system wants the process back: the second call, with `true`, from another queue.
    /// `returned` is signalled when that call returns.
    func expire(returned: DispatchSemaphore? = nil, after delay: DispatchTimeInterval = .never) {
        DispatchQueue.global().async {
            // Not before the guard has asked.
            _ = self.asked.wait(timeout: .now() + 5)
            if delay != .never { Thread.sleep(forTimeInterval: delay.seconds) }
            let block = self.lock.withLock { self.block }
            block?(true)
            returned?.signal()
        }
    }
}

@Suite struct SuspensionGuardTests {
    @Test func grantedRunsTheWorkWhileTheAssertionIsHeld() throws {
        let fake = FakeAssertion(.grant)
        var heldDuringWork = false
        let value = fake.suspension.run("test") { () -> Int in
            heldDuringWork = fake.isHeld
            return 42
        }
        #expect(value == 42)
        #expect(heldDuringWork)
        // Let go once the work is over.
        #expect(fake.released.wait(timeout: .now() + 5) == .success)
        #expect(!fake.isHeld)
    }

    @Test func grantedPassesTheWorksErrorThrough() {
        struct Failure: Error {}
        let fake = FakeAssertion(.grant)
        #expect(throws: Failure.self) {
            _ = try fake.suspension.run("test") { () throws(Failure) -> Int in throw Failure() }
        }
        #expect(fake.released.wait(timeout: .now() + 5) == .success)
    }

    @Test func refusedDoesNotRunTheWork() {
        let fake = FakeAssertion(.refuse)
        var ran = false
        let value = fake.suspension.run("test") { () -> Int in
            ran = true
            return 1
        }
        #expect(value == nil)
        #expect(!ran)
    }

    @Test func noAnswerInTimeIsARefusalAndALateGrantIsLetGoAtOnce() {
        let fake = FakeAssertion(.never)
        var ran = false
        let value = fake.suspension(grantTimeout: .milliseconds(50)).run("test") { () -> Int in
            ran = true
            return 1
        }
        #expect(value == nil)
        #expect(!ran)
        let returned = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            fake.grantLate()
            returned.signal()
        }
        #expect(returned.wait(timeout: .now() + 5) == .success)
    }

    @Test func expiredWhileRunningStopsTheWorkAndHoldsOnUntilItEnds() {
        let fake = FakeAssertion(.grant)
        let stop = DispatchSemaphore(value: 0)
        let expiredReturned = DispatchSemaphore(value: 0)
        var stoppedByExpiry = false
        var expiredCallReturnedEarly = true
        let value = fake.suspension.run("test", onExpiry: { stop.signal() }) { () -> String in
            fake.expire(returned: expiredReturned)
            // The work stops when told to, as an interrupted SQLite call does.
            stoppedByExpiry = stop.wait(timeout: .now() + 5) == .success
            // The expired call is still holding on while the work winds down.
            expiredCallReturnedEarly = expiredReturned.wait(timeout: .now() + .milliseconds(100)) == .success
            return "stopped"
        }
        #expect(value == "stopped")
        #expect(stoppedByExpiry)
        #expect(!expiredCallReturnedEarly)
        // Both of the system's calls return once the work is over.
        #expect(expiredReturned.wait(timeout: .now() + 5) == .success)
        #expect(fake.released.wait(timeout: .now() + 5) == .success)
    }

    @Test func noneRunsTheWorkAsItIs() {
        #expect(SuspensionGuard.none.run("test") { 7 } == 7)
    }
}

@Suite struct CaptureQueueSuspensionTests {
    private func queue(at url: URL, _ fake: FakeAssertion) -> CaptureQueue { CaptureQueue(url: url, suspension: fake.suspension) }

    @Test func refusedAddIsStorageAndSavesNothing() throws {
        let plain = temporaryQueue()
        let refused = queue(at: plain.url, FakeAssertion(.refuse))
        #expect(throws: CaptureQueueError.storage) { try refused.add("Sam prefers aisle seats", source: .share) }
        #expect(throws: CaptureQueueError.storage) { try refused.queuedCount() }
        #expect(try plain.queuedCount() == 0)
    }

    @Test func grantedCallsWorkAndLetGo() throws {
        let fake = FakeAssertion(.grant)
        let granted = queue(at: temporaryQueue().url, fake)
        try granted.add("Sam prefers aisle seats", source: .share)
        #expect(fake.released.wait(timeout: .now() + 5) == .success)
        #expect(try granted.queuedCount() == 1)
    }

    /// The suspension comes while the call waits for another process's write lock: the wait ends
    /// at once instead of after the 5 s busy timeout, nothing is saved, and the next call works.
    @Test func expiryCutsALockWaitShort() throws {
        let fake = FakeAssertion(.grant)
        let plain = temporaryQueue()
        _ = try plain.queuedCount() // creates the file
        let guarded = queue(at: plain.url, fake)
        let other = try SQLiteConnection(path: plain.url.path)
        try other.execute("BEGIN IMMEDIATE")
        // While the call waits for the lock.
        fake.expire(after: .milliseconds(300))
        let start = Date()
        #expect(throws: CaptureQueueError.storage) { try guarded.add("Sam prefers aisle seats", source: .share) }
        #expect(Date().timeIntervalSince(start) < 3)
        try other.execute("ROLLBACK")
        #expect(try plain.queuedCount() == 0)
        try guarded.add("Sam prefers aisle seats", source: .share)
        #expect(try plain.queuedCount() == 1)
    }

    @Test func aBriefLockIsStillWaitedFor() throws {
        let plain = temporaryQueue()
        _ = try plain.queuedCount()
        let other = try SQLiteConnection(path: plain.url.path)
        try other.execute("BEGIN IMMEDIATE")
        let box = UncheckedBox(other)
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(200)) { try? box.value.execute("ROLLBACK") }
        try plain.add("Sam prefers aisle seats", source: .share)
        #expect(try plain.queuedCount() == 1)
    }

    @Test func anInterruptedConnectionStartsNothing() throws {
        let plain = temporaryQueue()
        _ = try plain.queuedCount()
        let interruption = SQLiteInterruption()
        let db = try SQLiteConnection(path: plain.url.path, interruption: interruption)
        interruption.interrupt()
        #expect(throws: SQLiteError.self) { try db.execute("SELECT 1") }
        #expect(throws: SQLiteError.self) { try SQLiteConnection(path: plain.url.path, interruption: interruption) }
    }
}

extension DispatchTimeInterval {
    var seconds: TimeInterval {
        switch self {
        case let .seconds(n): TimeInterval(n)
        case let .milliseconds(n): TimeInterval(n) / 1_000
        case let .microseconds(n): TimeInterval(n) / 1_000_000
        case let .nanoseconds(n): TimeInterval(n) / 1_000_000_000
        default: 0
        }
    }
}

/// Hands a non-Sendable value to another queue, in a test that orders the access itself.
private struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
