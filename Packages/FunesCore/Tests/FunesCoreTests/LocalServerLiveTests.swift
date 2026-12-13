import Foundation
import FunesProtocol
import Testing
@testable import FunesCore

/// Live smoke tests against a running LM Studio (model providers §9; manual, off in test.sh and CI):
/// the chat model through Test Connection, a New memories split and a search answer, each with
/// made-up text only.
///
/// `FUNES_LIVE_LMSTUDIO=1 swift test --package-path Packages/FunesCore --filter LocalServerLiveTests`
/// - `FUNES_LMSTUDIO_BASE`: the server's address when it isn't the preset's (`http://127.0.0.1:1234/v1`).
/// - `FUNES_LMSTUDIO_CHAT_MODEL`: the chat model, by default `qwen/qwen4-35b-a3b`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["FUNES_LIVE_LMSTUDIO"] == "1"), .serialized)
struct LocalServerLiveTests {
    static var endpoint: ProviderEndpoint {
        var e = ProviderEndpoint.lmStudio()
        if let base = ProcessInfo.processInfo.environment["FUNES_LMSTUDIO_BASE"].flatMap(URL.init(string:)) { e.baseURL = base }
        return e
    }
    static var model: String { ProcessInfo.processInfo.environment["FUNES_LMSTUDIO_CHAT_MODEL"] ?? "qwen/qwen4-35b-a3b" }
    static func client() throws -> OpenAICompatibleClient { try OpenAICompatibleClient(endpoint: endpoint, model: model, apiKey: nil) }

    @Test func listsTheModelAndPassesTestConnection() async throws {
        let client = try Self.client()
        #expect(client.locality == .localServer)
        #expect(try await client.listModels().contains(Self.model))
        // The app's timeout (Settings' Test Connection).
        let proposal = try await ModelRouter.testConnection(client)
        #expect(!proposal.title.isEmpty)
    }

    /// With the app's timeouts (classification 20 s, split 180 s), so a model LM Studio still has to load can fail it: run
    /// it after Test Connection, or alone with the model loaded.
    @Test func splitsANewMemory() async throws {
        let env = try NewMemoryPipelineTests.Env()
        let capture = try await env.captures.capture(NewMemoryPipelineTests.threeClaims, now: t0)
        let outcomes = try await env.run(splittingProcessor(env.v, try Self.client(), log: env.log))
        #expect(outcomes == [.done(engine: ModelRouter.engine(try Self.client()))])
        let group = try #require(try await env.suggestions.group(id: capture.suggestionID))
        #expect(group.pieces.count >= 2)
    }

    /// A chat request and, a second later, an embedding request: with LM Studio's default (one model loaded on demand
    /// at a time) the embedding request aborts the chat model's load, and Funes retries it. Run it with no model loaded
    /// (`lms unload --all`) to see the abort; with the chat model loaded it still has to swap.
    @Test func survivesAnEmbeddingRequestDuringTheChatModelsLoad() async throws {
        let client = try Self.client()
        let embedder = try OpenAICompatibleEmbedder(endpoint: Self.endpoint, model: "text-embedding-qwen3-embedding-0.6b", apiKey: nil)
        async let chat = ModelRouter.testConnection(client)
        try await Task.sleep(for: .seconds(1))
        let vectors = try await embedder.embed(["A made-up note about tea."], as: .document)
        #expect(vectors.first?.count == 1024)
        #expect(try await !chat.title.isEmpty)
    }

    /// The other way round: an embedding request, and a chat request before its model has loaded, which cancels that
    /// load ("Operation canceled."); Funes retries the embedding.
    @Test func survivesAChatRequestDuringTheEmbeddingModelsLoad() async throws {
        let client = try Self.client()
        let embedder = try OpenAICompatibleEmbedder(endpoint: Self.endpoint, model: "text-embedding-qwen3-embedding-0.6b", apiKey: nil)
        async let vectors = embedder.embed(["A made-up note about tea."], as: .document)
        try await Task.sleep(for: .milliseconds(50))
        let proposal = try await ModelRouter.testConnection(client)
        #expect(!proposal.title.isEmpty)
        #expect(try await vectors.first?.count == 1024)
    }

    @Test func answersASearch() async throws {
        let env = try SearchAnswererTests.Env()
        let coffee = try env.memory("Coffee order", "My usual coffee order is a cortado with oat milk.")
        let run = try env.memory("Running", "I run on Tuesdays and Saturdays, about 8 km.")
        let answer = try await env.answerer.answer("What coffee do I order?", ids: [coffee.id, run.id],
                                                   router: ModelRouter(classifier: try Self.client(), onDevice: nil),
                                                   now: t0)
        #expect(answer.outcome == .answered)
        #expect(answer.claims.flatMap(\.citations).contains { $0.memoryID == coffee.id })
    }
}
