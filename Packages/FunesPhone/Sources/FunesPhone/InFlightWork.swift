import Foundation

/// The app's capture-queue work in flight (deliveries, and what the network path watcher and the
/// extensions' signal start), so the background refresh can wait for it before it returns.
///
/// When the `BGAppRefreshTask` handler returns, iOS may suspend the app at once. A wake-up often
/// starts more than the handler's own delivery: the network path changes too, and its delivery
/// runs beside the handler's (which then returns `.busy`). Returning while that runs is how the
/// app was suspended mid-call and killed (`0xdead10cc`). `CaptureQueue`'s `SuspensionGuard` keeps
/// each call safe; this keeps the refresh from ending in the middle of the work.
@MainActor
public final class InFlightWork {
    /// How long the refresh handler may run in all before it stops waiting: iOS gives a
    /// `BGAppRefreshTask` about 30 s. The wait adds nothing past this; the handler's own delivery
    /// and `overview.get` come first, bounded by their own timeouts.
    public static let refreshBudget: Duration = .seconds(20)

    /// Pieces of work running now.
    public private(set) var count = 0
    private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]

    public init() {}

    /// Runs `work`, counted as in flight until it ends.
    public func track<T>(_ work: () async -> T) async -> T {
        count += 1
        defer { end() }
        return await work()
    }

    /// Returns once nothing is in flight, or at `deadline`, or when the task is cancelled (iOS
    /// expired the refresh), whichever comes first. True when nothing is in flight.
    @discardableResult
    public func settle(by deadline: ContinuousClock.Instant) async -> Bool {
        guard count > 0, !Task.isCancelled, deadline > .now else { return count == 0 }
        let id = UUID()
        let timer = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            self?.resume(id)
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Checked again here: the work may have ended, or the task been cancelled, since.
                if count == 0 || Task.isCancelled {
                    continuation.resume()
                } else {
                    waiters[id] = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.resume(id) }
        }
        timer.cancel()
        return count == 0
    }

    private func end() {
        count -= 1
        guard count == 0 else { return }
        let ready = waiters.values
        waiters = [:]
        ready.forEach { $0.resume() }
    }

    private func resume(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume()
    }
}
