import Foundation
import FunesCore
import FunesProtocol

/// Search answers with the user's settings (FR-AI-17, memory processing §10): the Vault's Ask and,
/// from the companion, the iPhone's. Each answer builds its router from Settings ▸ AI at
/// the time it's asked, so a change of model applies to the next Ask.
@MainActor
final class SearchAnswersController: SearchAnswering {
    let environment: VaultEnvironment
    let settings: ModelSettings
    private let answerer: SearchAnswerer

    init(environment: VaultEnvironment, settings: ModelSettings) {
        self.environment = environment
        self.settings = settings
        answerer = SearchAnswerer(store: environment.store, search: environment.search, activity: environment.activity)
    }

    /// Search answers are on.
    var isOn: Bool { settings.searchAnswersOn }

    /// When a search is answered without asking. Apple on-device takes 30 s or more, so its answers
    /// are only asked for (memory processing §10.6).
    var trigger: AnswerTrigger { settings.searchAnswersOnDevice ? .ask : settings.searchAnswersTrigger }

    /// "Claude (Claude Code) · opus", "Anthropic · claude-haiku-5-5", "Apple on-device": the model
    /// is part of it, so the iPhone drops its card when only the model changes (ADR-0030 §6).
    var engineName: String { settings.searchAnswersName }

    /// The effective account's name alone, for the error lines that send you to its page.
    private var accountName: String { settings.searchAnswersAccount.map(settings.name) ?? engineName }

    /// Cloud requests per day, for the card at the cap.
    var dailyCap: Int { settings.dailyCap }

    /// The cloud limit's name, for "1 memory above Internal wasn't read".
    var cloudLimitName: String {
        switch settings.cloudLimit {
        case let .upTo(level): level.title
        case .never: String(localized: "the cloud limit")
        }
    }

    /// The model that would answer, for `status.get`: nil while answers are off or nothing can
    /// answer (no model on device, a plan that isn't installed, an account without its key, a
    /// choice without a model).
    func engine() async -> SearchAnswerEngine? {
        guard isOn else { return nil }
        let id: String
        switch settings.resolve(.searchAnswers).model {
        case .onDevice:
            return AppleFoundationGenerator.isAvailable ? SearchAnswerEngine(name: engineName, locality: .onDevice) : nil
        case .rules, .unresolved:
            return nil
        case let .model(account, _):
            id = account
        }
        if let plan = PlanKind(rawValue: id) {
            return settings.executables[plan] == nil ? nil : SearchAnswerEngine(name: engineName, locality: .cloud, trigger: trigger)
        }
        guard let account = settings.account(id), !settings.needsKey(account) else { return nil }
        // Never waits (status.get is the phone's 3 s probe): the last known locality, and cloud
        // until it's known (fail closed).
        let endpoint = account.endpoint
        if resolved[endpoint] == nil {
            Task.detached(priority: .utility) { [weak self] in
                let locality = endpoint.locality()
                await MainActor.run { self?.resolved[endpoint] = locality }
            }
        }
        return SearchAnswerEngine(name: engineName, locality: resolved[endpoint] ?? .cloud, trigger: trigger)
    }

    /// Providers' resolved localities, for `engine()`.
    private var resolved: [ProviderEndpoint: Locality] = [:]

    /// Whether the effective model is Apple on-device, which reads at most 5 results.
    var readsAtMost: Int { settings.searchAnswersOnDevice ? SearchAnswerer.onDeviceMemoryCount : SearchAnswerer.memoryCount }

    func answer(_ query: String, ids: [UUID], actor: Actor = .user, via: ActivityEvent.Via = .app,
                automatic: Bool = false) async throws -> SearchAnswer {
        try await answer(query, ids: ids, filter: nil, actor: actor, via: via, automatic: automatic)
    }

    /// `filter`: what the results were searched with; with learned facts in use, the answer reads only the shown
    /// results plain search puts in its top results under it (until 13d).
    func answer(_ query: String, ids: [UUID], filter: MemoryFilter?, actor: Actor = .user, via: ActivityEvent.Via = .app,
                automatic: Bool = false) async throws -> SearchAnswer {
        try await answer(query, ids: ids, filter: filter, facts: true, actor: actor, via: via, automatic: automatic)
    }

    /// `facts`: whoever shows it shows learned facts as ADR-0032 requires (the card here, a phone with the `facts`
    /// capability); false reads 13b's plain selection, with nothing Funes inferred in it.
    func answer(_ query: String, ids: [UUID], filter: MemoryFilter?, facts: Bool, actor: Actor = .user, via: ActivityEvent.Via = .app,
                automatic: Bool = false) async throws -> SearchAnswer {
        try await answer(query, ids: ids, filter: filter, facts: facts, checked: facts, actor: actor, via: via, automatic: automatic)
    }

    /// `checked`: whoever shows it shows checked timeline claims (the card here, a phone with the `checked` capability,
    /// 13e.2); false sends no rows.
    func answer(_ query: String, ids: [UUID], filter: MemoryFilter?, facts: Bool, checked: Bool, actor: Actor = .user,
                via: ActivityEvent.Via = .app, automatic: Bool = false) async throws -> SearchAnswer {
        // Checked with the same settings the router is built from, on the main actor (§10.6).
        if automatic, !(isOn && trigger.fires(for: query)) { throw SearchAnswerError.askRequired }
        let build = settings.searchAnswerRouterBuilder(cap: settings.cap(store: environment.store, activity: environment.activity))
        let router: ModelRouter
        do {
            router = try await Task.detached(priority: .userInitiated) { try build() }.value
        } catch {
            // The client couldn't be made (a provider without its key): no call, but the attempt is logged.
            let failure = SearchAnswerError.provider(error as? ProviderError ?? .unavailable)
            answerer.logFailure(failure, engine: nil, actor: actor, via: via)
            throw failure
        }
        defer { settings.collectUsage(from: router) }
        do {
            return try await answerer.answer(query, ids: ids, filter: filter, facts: facts, checked: checked, router: router, actor: actor,
                                             via: via)
        } catch SearchAnswerError.provider(.unavailable) {
            // A plan's CLI says why it's unavailable: paused after a tool event, or too old.
            if let plan = settings.searchAnswersPlan, let client = settings.subscriptionClient(plan) {
                if CLIRunner.isBlocked(client.id) { throw SearchAnswerError.toolBlocked }
                if case .needsUpdate? = settings.subscriptionStatus[plan] { throw SearchAnswerError.needsUpdate }
            }
            throw SearchAnswerError.provider(.unavailable)
        }
    }

    /// The card's line for a failure (§10.5), and whether Try Again can help.
    func message(for error: SearchAnswerError) -> (text: String, retry: Bool) {
        switch error {
        case .secretInSearch:
            return (String(localized: "Your search looks like it contains a secret, so it wasn't sent."), false)
        case .capReached:
            return (String(localized: "Today's \(dailyCap) cloud requests are used up. Search still works; answers are back tomorrow."), false)
        case .timeout:
            return (String(localized: "Took too long. Try again."), true)
        case .invalidOutput:
            return (String(localized: "The model's answer couldn't be read. Try again."), true)
        case .outputLimit:
            return (String(localized: "The model's answer ran past its length limit. Try again."), true)
        case .tooLongForOnDevice:
            return (String(localized: "This search is too long for the on-device model."), false)
        case .vault:
            return (String(localized: "Funes couldn't read your vault. Try again."), true)
        case .needsUpdate:
            return (String(localized: "\(engineName) needs an update on your Mac."), false)
        case .toolBlocked:
            return (String(localized: "\(engineName) is paused: test its connection in Settings ▸ AI ▸ Models & Accounts ▸ \(accountName)."), false)
        case .askRequired:
            return (String(localized: "Press ⌘⏎ to ask about this search."), false)
        case .factsChanged:
            return (String(localized: "What Funes knows about your memories changed while it was answering. Try again."), true)
        case let .provider(providerError):
            let tool = settings.searchAnswersPlan?.tool
            switch providerError {
            case .unauthorized:
                if let tool { return (String(localized: "\(tool) isn't signed in on your Mac."), false) }
                return (String(localized: "\(engineName) didn't accept the API key. Check it in Settings ▸ AI ▸ Models & Accounts ▸ \(accountName)."), false)
            case .unavailable:
                if settings.searchAnswersOnDevice, !AppleFoundationGenerator.isAvailable {
                    return (String(localized: "Choose a model to answer searches in Settings ▸ AI ▸ Features ▸ Search answers."), false)
                }
                if let tool { return (String(localized: "\(tool) isn't available: check it in Settings ▸ AI ▸ Models & Accounts ▸ \(accountName)."), true) }
                return (String(localized: "\(engineName) isn't available right now."), true)
            case .rateLimited:
                return (String(localized: "\(engineName) says to slow down. Try again later."), true)
            case .refused:
                return (String(localized: "The model declined to answer."), true)
            default:
                return (String(localized: "\(engineName) didn't answer. Try again."), true)
            }
        }
    }
}
