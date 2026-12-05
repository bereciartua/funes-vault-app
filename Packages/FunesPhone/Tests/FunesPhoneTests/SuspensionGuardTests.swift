import Foundation
import FunesProtocol
import Testing
@testable import FunesPhone

// These tests block threads by design: the guard is synchronous, and its waits are what's under
// test. So nothing here leans on spare capacity in GCD's global queues or in Swift's cooperative
// pool, which a busy CI runner doesn't have (PR 142's first CI run: the fake's grant, sent through
// `DispatchQueue.global()`, didn't come within the guard's 5 s, and the blocked tests starved
// other suites). The fake plays the system on threads of its own, each scenario's blocking part
// runs on a thread of its own (`onOwnThread`), and `theGuardDoesNotNeedTheGlobalQueues` runs them
// all with the global queues blocked (`FUNES_PHONE_STARVATION_TEST=1`, a pass of its own in
// `scripts/test.sh`, which also runs this package with a one-thread cooperative pool).

/// Plays the system's part in `performExpiringActivity`: calls the block on a thread of its own,
/// and can expire the assertion it granted.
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
            Thread.detachNewThread {
                self.lock.withLock { self.holding = true }
                block(false)
                self.lock.withLock { self.holding = false }
                self.released.signal()
            }
        case .refuse: Thread.detachNewThread { block(true) }
        case .never: break
        }
    }

    /// Grants now, after `never`; returns once the granted call does.
    func grantLate() {
        let block = lock.withLock { self.block }
        block?(false)
    }

    /// The system wants the process back: the second call, with `true`, from a thread of its own,
    /// `delay` after the guard asked. `returned` is signalled when that call returns.
    func expire(returned: DispatchSemaphore? = nil, after delay: TimeInterval = 0) {
        Thread.detachNewThread {
            _ = self.asked.wait(timeout: .now() + 5)
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            let block = self.lock.withLock { self.block }
            block?(true)
            returned?.signal()
        }
    }
}

/// Runs blocking work on a thread of its own and waits for it without holding a cooperative
/// thread.
func onOwnThread<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { continuation in
        Thread.detachNewThread { continuation.resume(returning: work()) }
    }
}

/// What each scenario saw, worked out on its own thread and checked by the tests.
enum GuardScenario {
    struct Granted: Sendable {
        var value: Int?
        var heldDuringWork: Bool
        var released: Bool
        var heldAfter: Bool
    }

    static func granted() -> Granted {
        let fake = FakeAssertion(.grant)
        var heldDuringWork = false
        let value = fake.suspension.run("test") { () -> Int in
            heldDuringWork = fake.isHeld
            return 42
        }
        let released = fake.released.wait(timeout: .now() + 5) == .success
        return Granted(value: value, heldDuringWork: heldDuringWork, released: released, heldAfter: fake.isHeld)
    }

    /// Whether the work's error came through, and the assertion was let go.
    static func grantedThrowing() -> (threw: Bool, released: Bool) {
        struct Failure: Error {}
        let fake = FakeAssertion(.grant)
        var threw = false
        do {
            _ = try fake.suspension.run("test") { () throws(Failure) -> Int in throw Failure() }
        } catch {
            threw = true
        }
        return (threw, fake.released.wait(timeout: .now() + 5) == .success)
    }

    static func refused() -> (value: Int?, ran: Bool) {
        let fake = FakeAssertion(.refuse)
        var ran = false
        let value = fake.suspension.run("test") { () -> Int in
            ran = true
            return 1
        }
        return (value, ran)
    }

    static func notAnswered() -> (value: Int?, ran: Bool, lateGrantReturned: Bool) {
        let fake = FakeAssertion(.never)
        var ran = false
        let value = fake.suspension(grantTimeout: .milliseconds(50)).run("test") { () -> Int in
            ran = true
            return 1
        }
        let returned = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            fake.grantLate()
            returned.signal()
        }
        return (value, ran, returned.wait(timeout: .now() + 5) == .success)
    }

    struct Expired: Sendable {
        var value: String?
        var stoppedByExpiry: Bool
        var expiredCallReturnedEarly: Bool
        var expiredCallReturned: Bool
        var released: Bool
    }

    static func expiredWhileRunning() -> Expired {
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
        return Expired(value: value, stoppedByExpiry: stoppedByExpiry, expiredCallReturnedEarly: expiredCallReturnedEarly,
                       expiredCallReturned: expiredReturned.wait(timeout: .now() + 5) == .success,
                       released: fake.released.wait(timeout: .now() + 5) == .success)
    }

    static func queue(at url: URL, _ fake: FakeAssertion) -> CaptureQueue { CaptureQueue(url: url, suspension: fake.suspension) }

    struct RefusedAdd: Sendable {
        var add: CaptureQueueError?
        var count: CaptureQueueError?
        var saved: Int?
    }

    static func refusedAdd() -> RefusedAdd {
        let plain = temporaryQueue()
        let refused = queue(at: plain.url, FakeAssertion(.refuse))
        return RefusedAdd(add: error { () throws(CaptureQueueError) in try refused.add("Sam prefers aisle seats", source: .share) },
                          count: error { () throws(CaptureQueueError) in _ = try refused.queuedCount() },
                          saved: try? plain.queuedCount())
    }

    static func grantedAdd() -> (added: Bool, released: Bool, saved: Int?) {
        let fake = FakeAssertion(.grant)
        let granted = queue(at: temporaryQueue().url, fake)
        let added = (try? granted.add("Sam prefers aisle seats", source: .share)) != nil
        let released = fake.released.wait(timeout: .now() + 5) == .success
        return (added, released, try? granted.queuedCount())
    }

    struct LockWait: Sendable {
        var add: CaptureQueueError?
        var seconds: TimeInterval
        var savedAfter: Int?
        var addedNext: Bool
        var savedNext: Int?
    }

    /// The suspension comes while the call waits for another process's write lock.
    static func expiryDuringALockWait() throws -> LockWait {
        let fake = FakeAssertion(.grant)
        let plain = temporaryQueue()
        _ = try plain.queuedCount() // creates the file
        let guarded = queue(at: plain.url, fake)
        let other = try SQLiteConnection(path: plain.url.path)
        try other.execute("BEGIN IMMEDIATE")
        // While the call waits for the lock.
        fake.expire(after: 0.3)
        let start = Date()
        let add = error { () throws(CaptureQueueError) in try guarded.add("Sam prefers aisle seats", source: .share) }
        let seconds = Date().timeIntervalSince(start)
        try other.execute("ROLLBACK")
        let savedAfter = try? plain.queuedCount()
        let addedNext = (try? guarded.add("Sam prefers aisle seats", source: .share)) != nil
        return LockWait(add: add, seconds: seconds, savedAfter: savedAfter, addedNext: addedNext, savedNext: try? plain.queuedCount())
    }

    /// Whether an unguarded add got past a lock held for 200 ms.
    static func briefLock() throws -> (added: Bool, saved: Int?) {
        let plain = temporaryQueue()
        _ = try plain.queuedCount()
        let other = try SQLiteConnection(path: plain.url.path)
        try other.execute("BEGIN IMMEDIATE")
        let box = UncheckedBox(other)
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 0.2)
            try? box.value.execute("ROLLBACK")
        }
        let added = (try? plain.add("Sam prefers aisle seats", source: .share)) != nil
        return (added, try? plain.queuedCount())
    }

    private static func error(_ body: () throws(CaptureQueueError) -> Void) -> CaptureQueueError? {
        do {
            try body()
            return nil
        } catch {
            return error
        }
    }
}

@Suite(.serialized) struct SuspensionGuardTests {
    @Test func grantedRunsTheWorkWhileTheAssertionIsHeld() async {
        let seen = await onOwnThread(GuardScenario.granted)
        #expect(seen.value == 42)
        #expect(seen.heldDuringWork)
        // Let go once the work is over.
        #expect(seen.released)
        #expect(!seen.heldAfter)
    }

    @Test func grantedPassesTheWorksErrorThrough() async {
        let seen = await onOwnThread(GuardScenario.grantedThrowing)
        #expect(seen.threw)
        #expect(seen.released)
    }

    @Test func refusedDoesNotRunTheWork() async {
        let seen = await onOwnThread(GuardScenario.refused)
        #expect(seen.value == nil)
        #expect(!seen.ran)
    }

    @Test func noAnswerInTimeIsARefusalAndALateGrantIsLetGoAtOnce() async {
        let seen = await onOwnThread(GuardScenario.notAnswered)
        #expect(seen.value == nil)
        #expect(!seen.ran)
        #expect(seen.lateGrantReturned)
    }

    @Test func expiredWhileRunningStopsTheWorkAndHoldsOnUntilItEnds() async {
        let seen = await onOwnThread(GuardScenario.expiredWhileRunning)
        #expect(seen.value == "stopped")
        #expect(seen.stoppedByExpiry)
        #expect(!seen.expiredCallReturnedEarly)
        // Both of the system's calls return once the work is over.
        #expect(seen.expiredCallReturned)
        #expect(seen.released)
    }

    @Test func noneRunsTheWorkAsItIs() {
        #expect(SuspensionGuard.none.run("test") { 7 } == 7)
    }

    /// The guard, the fake and these scenarios need no global-queue thread: with GCD's global
    /// queues blocked, each still comes out right. Blocking them stalls other tests, so this runs
    /// alone: `FUNES_PHONE_STARVATION_TEST=1 swift test --filter theGuardDoesNotNeedTheGlobalQueues`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FUNES_PHONE_STARVATION_TEST"] == "1",
                   "alone: FUNES_PHONE_STARVATION_TEST=1 swift test --filter theGuardDoesNotNeedTheGlobalQueues"))
    func theGuardDoesNotNeedTheGlobalQueues() async throws {
        let blocked = DispatchSemaphore(value: 0), blockers = 200
        let release = OnceFlag()
        let unblock = { @Sendable in
            guard release.set() else { return }
            for _ in 0..<blockers { blocked.signal() }
        }
        for qos in [DispatchQoS.QoSClass.default, .utility, .userInitiated] {
            for _ in 0..<blockers / 2 { DispatchQueue.global(qos: qos).async { blocked.wait() } }
        }
        // A hang guard: a thread of its own unblocks them eventually.
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 120)
            unblock()
        }
        defer { unblock() }
        let probe = OnceFlag()
        DispatchQueue.global().async { _ = probe.set() }
        try await Task.sleep(for: .milliseconds(500))
        try #require(!probe.isSet, "the global queues aren't blocked, so this run proves nothing")

        let start = ContinuousClock.now
        let granted = await onOwnThread(GuardScenario.granted)
        #expect(granted.value == 42 && granted.heldDuringWork && granted.released)
        let throwing = await onOwnThread(GuardScenario.grantedThrowing)
        #expect(throwing.threw && throwing.released)
        let refused = await onOwnThread(GuardScenario.refused)
        #expect(refused.value == nil && !refused.ran)
        let expired = await onOwnThread(GuardScenario.expiredWhileRunning)
        #expect(expired.value == "stopped" && expired.stoppedByExpiry && expired.expiredCallReturned && expired.released)
        let add = await onOwnThread(GuardScenario.grantedAdd)
        #expect(add.added && add.released && add.saved == 1)
        let wait = await onOwnThread { Result { try GuardScenario.expiryDuringALockWait() } }
        let lockWait = try wait.get()
        #expect(lockWait.add == .storage && lockWait.seconds < 3 && lockWait.savedAfter == 0 && lockWait.addedNext)
        // None waited out a timeout.
        #expect(ContinuousClock.now - start < .seconds(5))
    }
}

@Suite(.serialized) struct CaptureQueueSuspensionTests {
    @Test func refusedAddIsStorageAndSavesNothing() async {
        let seen = await onOwnThread(GuardScenario.refusedAdd)
        #expect(seen.add == .storage)
        #expect(seen.count == .storage)
        #expect(seen.saved == 0)
    }

    @Test func grantedCallsWorkAndLetGo() async {
        let seen = await onOwnThread(GuardScenario.grantedAdd)
        #expect(seen.added)
        #expect(seen.released)
        #expect(seen.saved == 1)
    }

    /// The wait for another process's write lock ends at once instead of after the 5 s busy
    /// timeout, nothing is saved, and the next call works.
    @Test func expiryCutsALockWaitShort() async throws {
        let seen = try await onOwnThread { Result { try GuardScenario.expiryDuringALockWait() } }.get()
        #expect(seen.add == .storage)
        #expect(seen.seconds < 3)
        #expect(seen.savedAfter == 0)
        #expect(seen.addedNext)
        #expect(seen.savedNext == 1)
    }

    @Test func aBriefLockIsStillWaitedFor() async throws {
        let seen = try await onOwnThread { Result { try GuardScenario.briefLock() } }.get()
        #expect(seen.added)
        #expect(seen.saved == 1)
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

/// Set once, from any thread.
final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    /// Sets it; whether this call was the first.
    func set() -> Bool { lock.withLock { defer { value = true }; return !value } }
}

/// Hands a non-Sendable value to another thread, in a test that orders the access itself.
private struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
