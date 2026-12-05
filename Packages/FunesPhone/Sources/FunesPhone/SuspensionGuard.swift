import Foundation
import Synchronization

/// Keeps iOS from suspending the process while a call runs: a background-execution assertion for
/// the length of the call, through `ProcessInfo.performExpiringActivity`, which the app and its
/// extensions can all use.
///
/// iOS kills a process that is suspended while it holds a lock on a file in the App Group
/// container (`0xdead10cc`). Closing the capture queue's connection after each call means no lock
/// outlives a call, but nothing stops iOS suspending the process during one: say a background
/// refresh completes while another task is reading the queue. The guard closes that gap (companion
/// protocol §6).
///
/// - **Granted:** the work runs on the caller's thread and the assertion is let go when it ends.
/// - **Refused** (the system is already suspending the process): the work doesn't start and
///   `run` returns nil. The capture queue then fails with `CaptureQueueError.storage`, so a
///   capture being added is reported as not saved, never dropped silently.
/// - **Expired while running** (the system wants to suspend now): `onExpiry` is called, so the
///   work can stop (the queue interrupts SQLite, which rolls back what isn't committed and lets
///   go of its lock), and the assertion is held until the work has ended, or `expiryGrace` has
///   passed. Whatever the work returns or throws is what `run` returns or throws.
public struct SuspensionGuard: Sendable {
    /// `performExpiringActivity(withReason:using:)`'s shape: calls `block` asynchronously, on
    /// another queue, with `false` once the assertion is held, which lasts until that call
    /// returns. A second, concurrent call with `true` says the process is about to be suspended;
    /// a first call with `true` says the assertion was refused.
    public typealias Assertion = @Sendable (_ reason: String, _ block: @escaping @Sendable (_ expired: Bool) -> Void) -> Void

    /// Nil runs the work as it is (macOS, where nothing suspends the tests).
    let assertion: Assertion?
    /// How long `run` waits for the assertion before giving up as refused.
    let grantTimeout: DispatchTimeInterval
    /// How long, once the assertion expires, it's held for the work to stop.
    let expiryGrace: DispatchTimeInterval

    public init(assertion: Assertion?, grantTimeout: DispatchTimeInterval = .seconds(5),
                expiryGrace: DispatchTimeInterval = .seconds(1)) {
        self.assertion = assertion
        self.grantTimeout = grantTimeout
        self.expiryGrace = expiryGrace
    }

    /// The system's assertion on iOS; elsewhere, none.
    public static var system: SuspensionGuard {
        #if os(iOS)
        SuspensionGuard(assertion: { reason, block in
            ProcessInfo.processInfo.performExpiringActivity(withReason: reason, using: block)
        })
        #else
        none
        #endif
    }

    /// Runs the work as it is.
    public static let none = SuspensionGuard(assertion: nil)

    /// Runs `body` on this thread while the process can't be suspended. Nil when the assertion
    /// was refused (or didn't come within `grantTimeout`), or expired before `body` began:
    /// `body` didn't run.
    public func run<T, E: Error>(_ reason: String, onExpiry: @escaping @Sendable () -> Void = {},
                                 _ body: () throws(E) -> T) throws(E) -> T? {
        guard let assertion else { return try body() }
        let activity = Activity(onExpiry: onExpiry, grace: expiryGrace)
        assertion(reason, activity.handle)
        guard activity.start(within: grantTimeout) else { return nil }
        defer { activity.finish() }
        return try body()
    }
}

/// One `run`'s assertion: what the system said, and whether the work is still going.
private final class Activity: Sendable {
    enum Phase {
        /// Asked; no answer yet.
        case asking
        /// Held; the work hasn't started.
        case granted
        case running
        /// The system wants the process back: no work may start.
        case expired
        /// Refused, given up on, or the work is over.
        case closed
    }

    private let phase = Mutex(Phase.asking)
    private let answered = DispatchSemaphore(value: 0)
    /// Left once, when the work ends or won't start; both of the system's calls wait on it.
    private let work = DispatchGroup()
    private let onExpiry: @Sendable () -> Void
    private let grace: DispatchTimeInterval

    init(onExpiry: @escaping @Sendable () -> Void, grace: DispatchTimeInterval) {
        self.onExpiry = onExpiry
        self.grace = grace
        work.enter()
    }

    /// The system's calls.
    func handle(expired: Bool) {
        if !expired {
            let granted = phase.withLock { current -> Bool in
                guard current == .asking else { return false }
                current = .granted
                return true
            }
            guard granted else { return }
            answered.signal()
            // The assertion lasts while this call does.
            work.wait()
            return
        }
        let before = phase.withLock { current -> Phase in
            let before = current
            switch current {
            case .asking, .granted: current = .expired
            case .running, .expired, .closed: break
            }
            return before
        }
        switch before {
        case .asking:
            // Refused before it was held.
            answered.signal()
        case .granted:
            // Held, but the work hadn't begun: it won't.
            break
        case .running:
            onExpiry()
            _ = work.wait(timeout: .now() + grace)
        case .expired, .closed:
            break
        }
    }

    /// Waits for the system's answer; true when the work may begin.
    func start(within timeout: DispatchTimeInterval) -> Bool {
        _ = answered.wait(timeout: .now() + timeout)
        let start = phase.withLock { current -> Bool in
            if current == .granted {
                current = .running
                return true
            }
            current = .closed
            return false
        }
        if !start { work.leave() }
        return start
    }

    /// The work is over: the assertion can go.
    func finish() {
        phase.withLock { $0 = .closed }
        work.leave()
    }
}
