import Foundation
import Synchronization
import Testing
@testable import FunesCore

/// `ModelSwitchGate`: while a local server drops requests for another model's sake, its requests for different models
/// take turns (spike results, Phase 6c.1, 12 Dec 2026).
@Suite struct ModelSwitchGateTests {
    /// Waits until the gate shows `running` and `waiting`.
    static func until(_ gate: ModelSwitchGate, running: Int, waiting: Int) async throws {
        for _ in 0..<1000 {
            let c = await gate.counts
            if c.running == running && c.waiting == waiting { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        Issue.record("gate never reached \(running) running, \(waiting) waiting: \(await gate.counts)")
    }

    /// A local endpoint on a port no other test uses, so its gate is its own.
    static func endpoint() -> ProviderEndpoint {
        ProviderEndpoint(id: "lmstudio", kind: .openAICompatible, baseURL: URL(string: "http://127.0.0.1:\(Int.random(in: 20_000...60_000))/v1")!)
    }

    @Test func untilTheServerDropsARequestNothingWaits() async throws {
        let gate = ModelSwitchGate()
        try await gate.enter("chat")
        try await gate.enter("embed")
        #expect(await gate.counts == (2, 0))
        #expect(await !gate.takingTurns)
    }

    @Test func oneModelsRequestsRunSideBySide() async throws {
        let gate = ModelSwitchGate()
        await gate.dropped()
        try await gate.enter("chat")
        try await gate.enter("chat")
        #expect(await gate.counts == (2, 0))
        await gate.leave("chat")
        await gate.leave("chat")
        #expect(await gate.counts == (0, 0))
    }

    @Test func anotherModelWaitsAndRequestsAreServedInOrder() async throws {
        let gate = ModelSwitchGate()
        await gate.dropped()
        let order = Mutex<[String]>([])
        try await gate.enter("embed")
        let chat = Task {
            try await gate.enter("chat")
            order.withLock { $0.append("chat") }
        }
        try await Self.until(gate, running: 1, waiting: 1)
        // A new embedding request queues behind the chat request instead of joining the running one.
        let embed = Task {
            try await gate.enter("embed")
            order.withLock { $0.append("embed") }
        }
        try await Self.until(gate, running: 1, waiting: 2)
        #expect(order.withLock { $0 }.isEmpty)
        await gate.leave("embed")
        try await chat.value
        try await Self.until(gate, running: 1, waiting: 1)
        #expect(order.withLock { $0 } == ["chat"])
        await gate.leave("chat")
        try await embed.value
        #expect(order.withLock { $0 } == ["chat", "embed"])
        await gate.leave("embed")
        #expect(await gate.counts == (0, 0))
    }

    /// A request that started before the server dropped one still counts: the other model waits for it.
    @Test func requestsFromBeforeTheTurnsAreWaitedFor() async throws {
        let gate = ModelSwitchGate()
        try await gate.enter("embed")
        await gate.dropped()
        let chat = Task { try await gate.enter("chat") }
        try await Self.until(gate, running: 1, waiting: 1)
        await gate.leave("embed")
        try await chat.value
        #expect(await gate.counts == (1, 0))
    }

    @Test func waitersForOneModelGoTogether() async throws {
        let gate = ModelSwitchGate()
        await gate.dropped()
        try await gate.enter("embed")
        let chats = (0..<3).map { _ in Task { try await gate.enter("chat") } }
        try await Self.until(gate, running: 1, waiting: 3)
        await gate.leave("embed")
        for t in chats { try await t.value }
        #expect(await gate.counts == (3, 0))
    }

    @Test func aCancelledWaiterLeavesTheQueue() async throws {
        let gate = ModelSwitchGate()
        await gate.dropped()
        try await gate.enter("embed")
        let chat = Task { try await gate.enter("chat") }
        try await Self.until(gate, running: 1, waiting: 1)
        chat.cancel()
        await #expect(throws: CancellationError.self) { try await chat.value }
        try await Self.until(gate, running: 1, waiting: 0)
        // The running model's requests go straight through again.
        try await gate.enter("embed")
        #expect(await gate.counts == (2, 0))
    }

    /// With no drop for its window (the user kept both models loaded), the turns stop, and whoever waits goes.
    @Test func theTurnsLapse() async throws {
        let start = ContinuousClock.now
        let elapsed = Mutex(Duration.zero)
        let gate = ModelSwitchGate(window: .seconds(600), now: { start + elapsed.withLock { $0 } })
        await gate.dropped()
        try await gate.enter("embed")
        let chat = Task { try await gate.enter("chat") }
        try await Self.until(gate, running: 1, waiting: 1)
        elapsed.withLock { $0 = .seconds(599) }
        #expect(await gate.takingTurns)
        elapsed.withLock { $0 = .seconds(600) }
        #expect(await !gate.takingTurns)
        // The next request admits the waiter; nothing waits any more.
        try await gate.enter("other")
        await gate.leave("other")
        try await chat.value
        try await gate.enter("third")
        #expect(await gate.counts == (3, 0))
    }

    @Test func oneServerOneGateHoweverItsAddressIsSpelt() {
        let k = { ModelSwitchGate.key(for: URL(string: $0)!) }
        #expect(k("http://127.0.0.1:1234/v1") == k("http://localhost:1234/v1/"))
        #expect(k("http://LOCALHOST:1234/v1") == k("http://[::1]:1234/v1"))
        #expect(k("http://127.0.0.1:1234/v1") != k("http://127.0.0.1:1235/v1"))
        #expect(k("http://192.168.1.20:1234/v1") == "192.168.1.20:1234")
        #expect(k("http://192.168.1.20/v1") == "192.168.1.20:80")
    }

    /// Through the HTTP client: no turns until the server drops a request, then a request for another model waits for
    /// the running one's answer.
    @Test func aServerTakesTurnsOnceItDropsARequest() async throws {
        let endpoint = Self.endpoint()
        let gate = ModelSwitchGate.gate(ModelSwitchGate.key(for: endpoint.baseURL))
        let dropped = Mutex(false)
        let answered = Mutex<[String]>([])
        let chatSent = Mutex<ContinuousClock.Instant?>(nil)
        let embedWaited = Mutex<Duration?>(nil)
        let stub = StubURLProtocol.Session { req in
            let model = req.json["model"] as? String ?? ""
            if model == "chat", !dropped.withLock({ let was = $0; $0 = true; return was }) { return ModelProviderTests.abortedLoad }
            answered.withLock { $0.append(model) }
            if model == "embed", let sent = chatSent.withLock({ $0 }) { embedWaited.withLock { $0 = .now - sent } }
            if model == "chat" {
                chatSent.withLock { $0 = .now }
                var reply = StubURLProtocol.Reply.json(ModelProviderTests.openAICompletion)
                reply.delay = .seconds(1)
                return reply
            }
            return .json(["data": [["index": 0, "embedding": [Float](repeating: 0.1, count: 1024)]]])
        }
        let chat = try OpenAICompatibleClient(endpoint: endpoint, model: "chat", apiKey: nil, session: stub.session)
        let embedder = try OpenAICompatibleEmbedder(endpoint: endpoint, model: "embed", dimensions: 1024, apiKey: nil, session: stub.session)
        #expect(await !gate.takingTurns)
        try await HTTPClient.$abortedLoadRetryDelays.withValue([.zero, .zero]) {
            async let answer = chat.generate(ModelProviderTests.request)
            // Sent while the retried chat request runs (its reply takes 1 s): it waits for it.
            while chatSent.withLock({ $0 }) == nil { try await Task.sleep(for: .milliseconds(5)) }
            async let vectors = embedder.embed(["note"], as: .document)
            _ = try await (answer, vectors)
        }
        #expect(await gate.takingTurns)
        #expect(answered.withLock { $0 } == ["chat", "embed"])
        // The embedding request reached the server only once the chat answer (1 s) was in.
        #expect(try #require(embedWaited.withLock { $0 }) >= .seconds(1))
        #expect(stub.answers == 3)
    }
}
