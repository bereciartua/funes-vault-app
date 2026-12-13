import Foundation
import Synchronization

/// Keeps one local server's requests for different models from overlapping while that server drops requests for
/// another model's sake (`HTTPClient.abortedLoad`). LM Studio does that by default: it keeps one model loaded on
/// demand at a time, so a request for the other model cuts short a load, or unloads a model with requests still
/// queued for it (spike results, Phase 6c.1, 12 Dec 2026). Retries alone don't get through a stream of them (an
/// embedding pass against a chat call): each request aborts the other's load.
///
/// Every request to a local server passes through its gate, which counts them per model. Only while the server has
/// dropped one in the last `window` do the turns apply: requests for the model being served run side by side, one for
/// another model waits until they finish (those that started before the turns did included), and while it waits, new
/// requests for the first model queue behind it, so requests are served in order. A request whose own timeout runs out
/// while it waits fails as a timeout (a query's embedding, 10 s, then searches with bge-small alone). With no drop
/// for `window`, as after the user keeps both models loaded in LM Studio, the turns stop; a server that never drops
/// one (Ollama, or LM Studio with "Only Keep Last JIT Loaded Model" off) never takes turns.
actor ModelSwitchGate {
    /// How long the turns last after the server's last dropped request.
    static let window: Duration = .seconds(600)

    private static let gates = Mutex<[String: ModelSwitchGate]>([:])

    /// The gate of the server at `key` (`key(for:)`), made on first use.
    static func gate(_ key: String) -> ModelSwitchGate {
        gates.withLock { gates in
            if let gate = gates[key] { return gate }
            let gate = ModelSwitchGate()
            gates[key] = gate
            return gate
        }
    }

    /// One key per server, however its accounts spell its address: the host (a loopback address or `localhost` as
    /// 127.0.0.1) and port.
    static func key(for url: URL) -> String {
        var host = (url.host() ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" || host == "::1" || host.hasPrefix("127.") { host = "127.0.0.1" }
        let port = url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80)
        return "\(host):\(port)"
    }

    private struct Waiter {
        let id: UUID
        let model: String
        let continuation: CheckedContinuation<Void, any Error>
    }

    /// Requests under way, per model.
    private var running: [String: Int] = [:]
    private var waiters: [Waiter] = []
    private var lastDrop: ContinuousClock.Instant?
    private let window: Duration
    private let now: @Sendable () -> ContinuousClock.Instant

    /// `now` is for tests.
    init(window: Duration = ModelSwitchGate.window, now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }) {
        self.window = window
        self.now = now
    }

    /// Whether requests take turns now: the server dropped one within `window`.
    var takingTurns: Bool { lastDrop.map { now() - $0 < window } ?? false }

    /// The server dropped a request for another model's sake: requests take turns from now on, for `window`.
    func dropped() {
        lastDrop = now()
    }

    /// Waits until a request for `model` may go; pair it with `leave(_:)`. Throws `CancellationError` if cancelled first.
    func enter(_ model: String) async throws {
        if !takingTurns || (waiters.isEmpty && running.keys.allSatisfy { $0 == model }) {
            running[model, default: 0] += 1
            return
        }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    waiters.append(Waiter(id: id, model: model, continuation: continuation))
                }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    /// A request for `model` that `enter` let through is done.
    func leave(_ model: String) {
        if let n = running[model] { running[model] = n > 1 ? n - 1 : nil }
        admit()
    }

    private func cancel(_ id: UUID) {
        guard let i = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: i).continuation.resume(throwing: CancellationError())
        admit()
    }

    /// Lets the first waiter through, with the waiters right behind it for the same model, once nothing runs for
    /// another model; every waiter, once the turns have lapsed.
    private func admit() {
        while let model = waiters.first?.model, !takingTurns || running.keys.allSatisfy({ $0 == model }) {
            let next = waiters.removeFirst()
            running[next.model, default: 0] += 1
            next.continuation.resume()
        }
    }

    /// For tests: how many requests run and wait.
    var counts: (running: Int, waiting: Int) { (running.values.reduce(0, +), waiters.count) }
}
