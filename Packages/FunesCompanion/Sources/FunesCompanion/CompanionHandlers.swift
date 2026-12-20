import CryptoKit
import Foundation
import FunesCore
import FunesProtocol
import os
import Synchronization

private let logger = Logger(subsystem: Identifiers.macLoggerSubsystem, category: "companion")

/// The vault services the companion methods use.
public struct CompanionServices: Sendable {
    public let store: VaultStore
    public let devices: DeviceService
    public let captures: CaptureService
    public let suggestions: SuggestionService
    public let search: SearchService
    public let agents: AgentService
    public let activity: any ActivityRecorder
    /// Search answers with the Mac's settings (v0.6); without it `memories.answer` is `answers_off`.
    public var answers: (any SearchAnswering)?
    /// How learned facts are worded for the phone (v0.10): the Mac's String Catalog.
    public var factsWording: any FactsWording
    /// People & history for the phone (13d.2, §4.3); without it `people.*` is `unknown_method` and `status.get` has no
    /// `people`.
    public var people: CompanionPeople?

    public init(store: VaultStore, devices: DeviceService, captures: CaptureService, suggestions: SuggestionService,
                search: SearchService, agents: AgentService, activity: any ActivityRecorder, answers: (any SearchAnswering)? = nil,
                factsWording: any FactsWording = EnglishFactsWording(), people: CompanionPeople? = nil) {
        self.store = store
        self.devices = devices
        self.captures = captures
        self.suggestions = suggestions
        self.search = search
        self.agents = agents
        self.activity = activity
        self.answers = answers
        self.factsWording = factsWording
        self.people = people
    }
}

/// The companion methods (§4). Each acts as the **owner** (access policy §6): no agent access,
/// panels or ceilings, but the same validation and secret scanner, and Activity rows under
/// `device:<id>`. FunesCore logs the writes; this logs the reads. `status.get`, the phone's
/// reachability probe, isn't logged.
public final class CompanionHandlers: Sendable {
    public static let callTimeout: Duration = .seconds(10)
    /// `memories.answer`'s own deadline (§7): the model's 45 s and the preparation.
    public static let answerTimeout: Duration = .seconds(50)
    static let snippetLength = 160

    /// One `memories.answer` in flight per device: a new one cancels the previous (§7).
    private let answering = Mutex<[UUID: (token: UUID, task: Task<(SearchAnswerEngine, SearchAnswer), any Error>)]>([:])

    let services: CompanionServices
    let macName: @Sendable () -> String
    let appVersion: String
    /// The `approvals.*` methods (task 5.6); without it they're `unavailable`.
    let approvals: CompanionApprovals?
    /// The overview's days begin in the Mac's time zone (ADR-0025).
    let calendar: Calendar
    /// The deadlines of §7 (shorter in tests).
    let callLimit: Duration
    let answerLimit: Duration

    public init(services: CompanionServices, macName: @escaping @Sendable () -> String, appVersion: String,
                approvals: CompanionApprovals? = nil, calendar: Calendar = .autoupdatingCurrent,
                callTimeout: Duration = CompanionHandlers.callTimeout, answerTimeout: Duration = CompanionHandlers.answerTimeout) {
        self.services = services
        self.macName = macName
        self.appVersion = appVersion
        self.approvals = approvals
        self.calendar = calendar
        callLimit = callTimeout
        answerLimit = answerTimeout
    }

    /// The reply JSON for a request's plaintext. Never throws: every failure is an error reply.
    func handle(_ plaintext: Data, deviceID: UUID, limits: DeviceLimits, now: Date) async -> Data {
        let head: CompanionRequestHead
        do { head = try CompanionRequestHead(plaintext: plaintext) } catch { return Self.errorReply(id: "", error) }
        guard let method = head.method else {
            return Self.errorReply(id: head.id, CompanionError(.unknownMethod))
        }
        let device = deviceID
        // What this call can show (v0.10, §3): decided per call from its own caps, never a remembered phone version.
        let facts = head.showsFacts
        let checked = head.showsChecked
        let people = head.showsPeople
        if method == .memoriesAnswer {
            return await withTimeout(id: head.id, limit: answerLimit, error: CompanionError(.modelTimeout, message: "Deadline"),
                                     cancelsWork: true) { [self] in
                await run(MemoriesAnswer.self, head) { try await answer($0, device: device, facts: facts, checked: checked, now: now) }
            }
        }
        return await withTimeout(id: head.id, limit: callLimit) { [self] in
            switch method {
            case .statusGet: return await run(StatusGet.self, head) { _ in try await status(now: now, people: people) }
            case .capturesSubmit:
                return await run(CapturesSubmit.self, head) { try await submit($0, device: device, limits: limits, now: now) }
            case .overviewGet: return await run(OverviewGet.self, head) { try overview($0, device: device, now: now) }
            case .categoriesList: return await run(CategoriesList.self, head) { _ in try await categories(device: device, now: now) }
            case .memoriesSearch:
                return await run(MemoriesSearch.self, head) { try await search($0, device: device, facts: facts, now: now) }
            case .factsReject:
                return await run(FactsReject.self, head) { try await reject($0, device: device, facts: facts, people: people, now: now) }
            case .peopleDirectory:
                return await run(PeopleDirectoryGet.self, head) { _ in try await peopleDirectory(device: device, showsPeople: people, now: now) }
            case .peopleGet:
                return await run(PeopleGet.self, head) { try await peopleEntity($0, device: device, showsPeople: people, now: now) }
            case .memoriesAnswer: return Self.errorReply(id: head.id, CompanionError(.internalError))
            case .memoriesGet: return await run(MemoriesGet.self, head) { try await memory($0.id, device: device, now: now) }
            case .memoriesCreate: return await run(MemoriesCreate.self, head) { try await create($0, device: device, now: now) }
            case .memoriesUpdate: return await run(MemoriesUpdate.self, head) { try await update($0, device: device, now: now) }
            case .memoriesArchive:
                return await run(MemoriesArchive.self, head) { try await setStatus($0, .archived, device: device, now: now) }
            case .memoriesRestore:
                return await run(MemoriesRestore.self, head) { try await setStatus($0, .active, device: device, now: now) }
            case .memoriesDelete:
                return await run(MemoriesDelete.self, head) { try await setStatus($0, .deleted, device: device, now: now) }
            case .inboxList: return await run(InboxList.self, head) { try await inbox($0, device: device, now: now) }
            case .inboxGet: return await run(InboxGet.self, head) { try await inboxItem($0, device: device, now: now) }
            case .inboxApply: return await run(InboxApply.self, head) { try await apply($0, device: device, now: now) }
            case .inboxReject: return await run(InboxReject.self, head) { try await reject($0, device: device, now: now) }
            case .inboxRetry: return await run(InboxRetry.self, head) { try await retry($0, device: device, now: now) }
            case .inboxKeep: return await run(InboxKeep.self, head) { try await keep($0, device: device, now: now) }
            case .inboxReviewAgain: return await run(InboxReviewAgain.self, head) { try await reviewAgain($0, device: device, now: now) }
            case .deviceUnpair: return await run(DeviceUnpair.self, head) { _ in try await unpair(device: device, now: now) }
            case .approvalsList:
                return await run(ApprovalsList.self, head) { _ in try await desk().list(device: device, now: now) }
            case .approvalsGet:
                return await run(ApprovalsGet.self, head) { try await desk().detail($0, device: device, now: now) }
            case .approvalsAnswer:
                return await run(ApprovalsAnswer.self, head) { try await desk().answer($0, device: device, now: now) }
            case .approvalsSettingsGet:
                return await run(ApprovalsSettingsGet.self, head) { _ in try await desk().settings(device: device) }
            case .approvalsSettingsSet:
                return await run(ApprovalsSettingsSet.self, head) { try await desk().setSettings($0, device: device, now: now) }
            }
        }
    }

    // MARK: Methods

    func status(now: Date, people: Bool = false) async throws -> CompanionStatus {
        let pending = try await services.suggestions.pending().count
        let calledName = try services.store.profile().normalized().calledName
        let engine = await services.answers?.engine()
        return CompanionStatus(macName: macName(), appVersion: appVersion, serverTime: now, inboxPending: pending, vaultActive: true,
                               calledName: calledName,
                               searchAnswers: engine.map { SearchAnswersStatus(engine: $0.name, locality: AnswerLocality($0.locality), trigger: $0.trigger) },
                               factsRevision: await services.search.factsRevision(),
                               people: people ? await peopleStatus() : nil)
    }

    /// `memories.answer` (v0.6): the Mac re-reads the ids as the owner and answers from them
    /// (memory processing §10.3–10.4). A new call from the same device cancels this one, which
    /// ends its model call; the result never carries offsets or more than the claims.
    func answer(_ params: MemoryAnswerParams, device: UUID, facts: Bool = false, checked: Bool = false, now: Date) async throws
        -> MemoryAnswerResult {
        try params.validate()
        guard let answers = services.answers else { throw CompanionError(.answersOff) }
        // Registered before anything waits, so the same device's next Ask always cancels this one,
        // and this one can't cancel a newer one.
        let token = UUID()
        let task = Task { () throws -> (SearchAnswerEngine, SearchAnswer) in
            guard let engine = await answers.engine() else { throw CompanionError(.answersOff) }
            // Asked on its own by a phone whose status is older than the Mac's setting. `answer`
            // checks again as it chooses the model, in case the setting changes in between.
            let automatic = params.automatic == true
            if automatic, !engine.trigger.fires(for: params.query) { throw CompanionError(.askRequired) }
            try Task.checkCancellation()
            // The phone's filters: with learned facts in use, the answer reads only the shown results plain search
            // also puts in its top results under them (memory processing §11.9; 13d replaces this with its selection).
            // The phone's filters; with learned facts (a call with the `facts` capability), admission is recomputed from the
            // query and filters, never the ids alone; without it, 13b's plain selection, with nothing Funes inferred.
            // 13e.2: rows (and so checked claims) only for a call that shows them.
            return (engine, try await answers.answer(params.query, ids: params.ids, filter: Self.filter(params.filters), facts: facts,
                                                     checked: facts && checked, actor: .device(device), via: .companion,
                                                     automatic: automatic))
        }
        let previous = answering.withLock { inFlight -> Task<(SearchAnswerEngine, SearchAnswer), any Error>? in
            let old = inFlight[device]?.task
            inFlight[device] = (token, task)
            return old
        }
        previous?.cancel()
        defer { answering.withLock { if $0[device]?.token == token { $0[device] = nil } } }
        do {
            let (engine, answer) = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            let wording = services.factsWording
            // A call that can't show learned facts never gets an inferred claim: none can arise (13b's selection), and any
            // marked one would be dropped, counted in `dropped`.
            let shown = (facts ? answer.claims : answer.claims.filter { $0.inference == nil })
                .filter { checked || $0.check == nil }
            return MemoryAnswerResult(
                outcome: shown.isEmpty ? .noAnswer : .answered,
                claims: shown.map { claim in
                    let inf = facts ? claim.inference : nil
                    return MemoryAnswerResult.Claim(
                        text: claim.text, citations: claim.citations.map { .init(id: $0.memoryID, quote: $0.quote) },
                        inferred: inf.map { _ in true }, factIDs: inf?.factIDs, basis: inf?.basis,
                        why: inf?.why.map { Self.clip(wording.claimWhy($0)) },
                        corrections: inf.map { $0.corrections.map { c in var t = c.target; t.label = wording.label(c); return t } },
                        check: checked ? claim.check.map { .init(verdict: $0.verdict.rawValue, basis: $0.basis?.rawValue) } : nil)
                },
                read: answer.read, withheld: answer.withheld + (facts ? 0 : answer.unreadLinked),
                dropped: answer.dropped + answer.claims.count - shown.count, engine: engine.name,
                locality: AnswerLocality(answer.locality ?? engine.locality), durationMs: Int(answer.duration / .milliseconds(1)),
                bridges: facts && answer.factsRevision != nil ? answer.bridges : nil,
                unreadLinked: facts && answer.factsRevision != nil ? answer.unreadLinked : nil,
                note: facts ? answer.note.map(wording.note) : nil,
                factsRevision: facts ? answer.factsRevision : nil)
        } catch let error as SearchAnswerError {
            throw Self.code(for: error)
        } catch is CancellationError {
            throw CompanionError(.unavailable, message: "Cancelled")
        }
    }

    /// `memories.answer`'s errors (§4): `model_unavailable` carries the reason.
    static func code(for error: SearchAnswerError) -> CompanionError {
        switch error {
        case .capReached: CompanionError(.capReached)
        case .timeout: CompanionError(.modelTimeout)
        case .vault: CompanionError(.internalError)
        case .secretInSearch: CompanionError(.modelUnavailable, reason: "secret_in_search")
        case .invalidOutput: CompanionError(.modelUnavailable, reason: "invalid_output")
        case .outputLimit: CompanionError(.modelUnavailable, reason: "output_limit")
        case .provider(.unauthorized): CompanionError(.modelUnavailable, reason: "not_signed_in")
        case .provider(.rateLimited): CompanionError(.modelUnavailable, reason: "plan_limit")
        case .needsUpdate: CompanionError(.modelUnavailable, reason: "needs_update")
        case .toolBlocked: CompanionError(.modelUnavailable, reason: "tool_blocked")
        case .askRequired: CompanionError(.askRequired)
        case .factsChanged: CompanionError(.modelUnavailable, reason: "facts_changed")
        case .tooLongForOnDevice, .provider: CompanionError(.modelUnavailable, reason: "provider_error")
        }
    }

    /// Each capture on its own, so one bad capture doesn't refuse the rest. A duplicate
    /// `captureId` is accepted without storing anything (§6).
    func submit(_ params: CapturesSubmitParams, device: UUID, limits: DeviceLimits, now: Date) async throws -> CapturesSubmitResult {
        try params.validate()
        let admitted = await limits.admitCaptures(deviceID: device, count: params.captures.count, now: now)
        var accepted: [UUID] = []
        var rejected: [CaptureRejection] = []
        for (index, capture) in params.captures.enumerated() {
            guard index < admitted else {
                rejected.append(CaptureRejection(captureId: capture.captureId, reason: .rateLimited))
                continue
            }
            let text = capture.note.map { capture.text + "\n\n" + $0 } ?? capture.text
            do {
                _ = try await services.captures.capture(text, origin: .captureIPhone, captureID: capture.captureId,
                                                        deviceID: device, now: now)
                accepted.append(capture.captureId)
            } catch let error as VaultError {
                if error == .unauthenticated { throw error }
                rejected.append(CaptureRejection(captureId: capture.captureId, reason: Self.code(for: error).code))
            }
        }
        return CapturesSubmitResult(accepted: accepted, rejected: rejected)
    }

    /// Counts only (ADR-0025), so the Activity row carries none either.
    func overview(_ params: OverviewParams, device: UUID, now: Date) throws -> VaultOverview {
        var overview = try services.store.overview(params.range, now: now, calendar: calendar)
        for index in overview.agents.indices { overview.agents[index].kind = overview.agents[index].kind.forPhone }
        logRead("overview_viewed", device: device, now: now)
        return overview
    }

    func categories(device: UUID, now: Date) async throws -> [CompanionCategory] {
        let all = try services.store.categories()
        logRead("categories_listed", device: device, now: now)
        return all.map(CompanionCategory.init)
    }

    func search(_ params: MemorySearchParams, device: UUID, facts: Bool = false, now: Date) async throws -> MemorySearchResult {
        try params.validate()
        let filter = Self.filter(params.filters)
        // Read before ranking: if learned facts change meanwhile, the results look older than they are, never newer.
        let revision = facts ? await services.search.factsRevision() : nil
        let hits = try await services.search.vaultSearch(params.query, filter: filter, now: now)
        let offset = params.cursor.flatMap(Self.offset(from:)) ?? 0
        let limit = params.limit ?? 20
        let page = Array(hits.dropFirst(offset).prefix(limit))
        let memories = try services.store.memories(ids: page.map(\.memoryID))
        let byID = Dictionary(uniqueKeysWithValues: memories.map { ($0.id, $0) })
        // The passage that matches the search and its matches (FR-V-17), for the page returned only.
        let matches = try await services.search.bodyMatches(params.query, ids: page.map(\.memoryID))
        // With the `facts` capability, a result a link admitted (only those, as the Mac shows) carries its why line and
        // its corrections (v0.10). Without it, link-admitted results come back as ordinary results.
        var why: [UUID: (String, [FactsCorrectionTarget])] = [:]
        if revision != nil, !params.query.isEmpty {
            for hit in page {
                guard let line = hit.admission?.whyLine else { continue }
                let corrections = (try? await services.search.corrections(for: line)) ?? []
                why[hit.memoryID] = (Self.clip(services.factsWording.whyLine(line)),
                                     corrections.map { c in var t = c.target; t.label = services.factsWording.label(c); return t })
            }
        }
        let results = page.compactMap { byID[$0.memoryID] }.map { m in
            let snippet = matches[m.id]?.snippet(length: Self.snippetLength) ?? BodyMatches.plainSnippet(m.body, length: Self.snippetLength)
            return MemorySummary(id: m.id, title: m.title, snippet: snippet.text, snippetMatches: snippet.matches.isEmpty ? nil : snippet.matches,
                                 kind: m.kind, categories: m.categoryKeys, sensitivity: m.sensitivity, updatedAt: m.updatedAt,
                                 expiresAt: m.expiresAt, why: why[m.id]?.0, corrections: why[m.id].map { $0.1.isEmpty ? nil : $0.1 } ?? nil)
        }
        let next = offset + page.count < hits.count ? Self.cursor(offset + page.count) : nil
        logRead("memories_searched", device: device, now: now, counts: ["results": results.count])
        return MemorySearchResult(results: results, nextCursor: next, factsRevision: revision)
    }

    /// At most 160 characters (§4), cut at a word with an ellipsis.
    static func clip(_ s: String) -> String {
        guard s.count > snippetLength else { return s }
        let cut = s.prefix(snippetLength - 1)
        return String(cut[..<(cut.lastIndex(of: " ") ?? cut.endIndex)]) + "…"
    }

    /// `facts.reject` (v0.10): one correction target, applied as the Mac's own correction is (memory processing §11.8):
    /// first whether it's already in place (a repeat changes nothing), then its token, then the correction, recomputed at
    /// once. Needs the `facts` capability and learned facts in use.
    func reject(_ target: FactsCorrectionTarget, device: UUID, facts: Bool, people: Bool = false, now: Date) async throws -> FactsRejectResult {
        guard facts else { throw CompanionError(.invalidInput, message: "Needs the facts capability") }
        try target.validate()
        // One configuration, resolved up front: People's whenever People is open for this phone (as the Mac's page applies
        // its corrections; the same as search's in steady state), else search's; the reply's revisions come from it.
        var peopleOpen: (FactsSearchConfig, Bool)?
        if people, case let .open(config, learning)? = try? await peopleAccess() { peopleOpen = (config, learning) }
        guard let config = peopleOpen?.0 ?? services.search.facts else {
            throw CompanionError(.notFound, message: "Learned facts aren't in use")
        }
        switch try services.store.applyCorrection(target, config: config, activity: services.activity, actor: .device(device),
                                                  via: .companion, now: now) {
        case .applied, .already:
            await services.search.prepareFacts(now: now)
            let peopleRevision = peopleOpen.flatMap { try? services.store.peopleRevision(config: $0.0, learning: $0.1) }
            // Search's while learned facts are in search, else People's; neither (both turned off meanwhile): not found.
            guard let revision = await services.search.factsRevision() ?? peopleRevision else { throw CompanionError(.notFound) }
            return FactsRejectResult(factsRevision: revision, peopleRevision: peopleRevision)
        case .changed: throw CompanionError(.targetChanged)
        case .notFound: throw CompanionError(.notFound)
        case .invalid: throw CompanionError(.invalidInput)
        }
    }

    func memory(_ id: UUID, device: UUID, now: Date) async throws -> CompanionMemory {
        guard let memory = try services.store.memory(id: id) else { throw VaultError.notFound }
        let provenance = try services.store.provenance(memoryID: id)
        let deviceNames = try await deviceNames()
        let agentNames = try await agentNames()
        let labels = provenance.map { entry in
            ProvenanceLabel(at: entry.at, event: entry.event.rawValue,
                            label: Self.label(entry.actor, devices: deviceNames, agents: agentNames))
        }
        let shared = try await services.devices.sharing(memoryID: id)
        logRead("memory_viewed", device: device, now: now, ids: [id])
        return CompanionMemory(memory: memory, provenance: labels, sharedCount: shared.count, lastSharedAt: shared.last)
    }

    func create(_ params: MemoryCreateParams, device: UUID, now: Date) async throws -> MemoryCreated {
        let memory = try await services.devices.createMemory(deviceID: device, MemoryDraft(
            title: params.title, body: params.body, kind: params.kind, categoryKeys: params.categories,
            sensitivity: params.sensitivity, expiresAt: params.expiresAt), now: now)
        return MemoryCreated(id: memory.id, version: memory.version)
    }

    func update(_ params: MemoryUpdateParams, device: UUID, now: Date) async throws -> MemoryVersion {
        guard !params.changes.isEmpty else { throw CompanionError(.invalidInput, message: "No changes") }
        let memory = try await services.devices.updateMemory(deviceID: device, memoryID: params.id, Self.edit(params.changes),
                                                             expectedVersion: params.version, now: now)
        return MemoryVersion(version: memory.version)
    }

    func setStatus(_ ref: MemoryVersionRef, _ status: MemoryStatus, device: UUID, now: Date) async throws -> MemoryVersion {
        let memory = try await services.devices.setMemoryStatus(deviceID: device, memoryID: ref.id, to: status,
                                                                expectedVersion: ref.version, now: now)
        return MemoryVersion(version: memory.version)
    }

    func inbox(_ params: InboxListParams, device: UUID, now: Date) async throws -> InboxListResult {
        let pending = try await services.suggestions.pending()
        let offset = params.cursor.flatMap(Self.offset(from:)) ?? 0
        let page = Array(pending.dropFirst(offset).prefix(50))
        let deviceNames = try await deviceNames()
        let agentNames = try await agentNames()
        let processing = try await services.suggestions.processing(now: now)
        let items = page.map { s in
            Self.item(s, label: Self.sourceLabel(s, devices: deviceNames, agents: agentNames),
                      processing: processing[s.id].map { $0.isProcessing ? .processing : .failed })
        }
        let next = offset + page.count < pending.count ? Self.cursor(offset + page.count) : nil
        logRead("inbox_listed", device: device, now: now, counts: ["items": items.count])
        return InboxListResult(items: items, nextCursor: next)
    }

    static func item(_ s: Suggestion, label: String, processing: InboxProcessing? = nil) -> InboxItem {
        InboxItem(id: s.id, origin: s.origin, action: s.action, sourceLabel: label, targetMemoryId: s.targetMemoryID,
                  title: s.title, body: s.body, kind: s.kind ?? .fact, categories: s.categoryKeys,
                  sensitivity: s.sensitivity ?? .low, expiresAt: s.expiresAt, evidence: s.evidence, purpose: s.purpose,
                  createdAt: s.createdAt, targetMemoryVersion: s.targetMemoryVersion, groupId: s.groupID,
                  outsideScope: s.outsideScope, processing: processing)
    }

    /// One suggestion in full (companion protocol §4.2), as the Mac's card loads it: the memories
    /// it refers to, a split's pieces, staleness, the tidy-up's reasons and look-alikes.
    func inboxItem(_ params: SuggestionID, device: UUID, now: Date) async throws -> InboxDetail {
        let suggestions = services.suggestions
        guard let s = try await suggestions.suggestion(id: params.suggestionId), s.status == .pending else { throw VaultError.notFound }
        let deviceNames = try await deviceNames()
        let agentNames = try await agentNames()
        let processing = try await suggestions.processing(now: now)[s.id].map { $0.isProcessing ? InboxProcessing.processing : .failed }
        // The single target first, then the others in order (FunesCore's refs).
        var refs = s.targetMemoryID.map { [(id: $0, role: InboxMemoryRole.target)] } ?? []
        for t in try await suggestions.targets(suggestionID: s.id) where t.memoryID != s.targetMemoryID {
            refs.append((t.memoryID, Self.role(t.role)))
        }
        let pieces = s.action == .split ? try await suggestions.pieces(groupID: s.id) : []
        // A split also changes the memories its update and removal pieces name (memory processing §5.6).
        for piece in pieces where piece.action == .update || piece.action == .archive {
            if let id = piece.targetMemoryID, !refs.contains(where: { $0.id == id }) { refs.append((id, .target)) }
        }
        let byID = Dictionary(uniqueKeysWithValues: try services.store.memories(ids: refs.map(\.id)).map { ($0.id, $0) })
        let memories = refs.compactMap { ref in byID[ref.id].map { InboxMemory(role: ref.role, memory: $0) } }
        let record = TidyUpRecord.decode(s)
        let tidyUp = record.map { r in
            InboxTidyUp(reason: r.reason, archiveReason: r.archiveReason.flatMap { InboxArchiveReason(rawValue: $0.rawValue) },
                        kept: refs.compactMap { ref in r.kept?[ref.id].map { InboxTidyUp.Kept(memoryId: ref.id, text: $0) } })
        }
        let changed = try await suggestions.isStale(s)
        let stale = changed || memories.count < refs.count
        let revision = try await Self.revision(of: s, suggestions: suggestions, store: services.store)
        let detail = InboxDetail(
            item: Self.item(s, label: Self.sourceLabel(s, devices: deviceNames, agents: agentNames), processing: processing),
            memories: memories,
            pieces: pieces.map { Self.item($0, label: Self.sourceLabel($0, devices: deviceNames, agents: agentNames)) },
            stale: stale,
            tidyUp: tidyUp, similar: try await similar(s, excluding: Set(refs.map(\.id))), revision: revision)
        logRead("inbox_viewed", device: device, now: now, ids: [s.id])
        return detail
    }

    /// What the Mac's card points out for a create, an update or a merge: exact copies, then
    /// near ones, never a memory the card refers to; at most 2.
    private func similar(_ s: Suggestion, excluding refs: Set<UUID>) async throws -> [InboxSimilar] {
        guard [.create, .update, .merge].contains(s.action) else { return [] }
        var ids = try services.store.exactDuplicates(title: s.title, body: s.body)
        let names = try services.store.categories()
        let categoryNames = s.categoryKeys.map { key in names.first { $0.key == key }?.name ?? key }
        let near = (try? await services.search.nearDuplicates(title: s.title, body: s.body, kind: s.kind ?? .fact,
                                                               categoryNames: categoryNames)) ?? []
        for id in near where !ids.contains(id) { ids.append(id) }
        ids.removeAll(where: refs.contains)
        let byID = Dictionary(uniqueKeysWithValues: try services.store.memories(ids: Array(ids.prefix(2))).map { ($0.id, $0) })
        return ids.prefix(2).compactMap { byID[$0].map { InboxSimilar(id: $0.id, title: $0.title) } }
    }

    /// `inbox.get`'s revision: the suggestion's fields and action, its memories' ids, roles, stored
    /// and current versions (a missing one is -1), and a split's pieces with the memory each changes
    /// and its stored and current versions. An edit or a Review Again on the Mac changes it.
    static func revision(of s: Suggestion, suggestions: SuggestionService, store: VaultStore) async throws -> String {
        let targets = try await suggestions.targets(suggestionID: s.id)
        let pieces = s.action == .split ? try await suggestions.pieces(groupID: s.id) : []
        let ids = (s.targetMemoryID.map { [$0] } ?? []) + targets.map(\.memoryID) + pieces.compactMap(\.targetMemoryID)
        let current = Dictionary(try store.memories(ids: ids).map { ($0.id, $0.version) }, uniquingKeysWith: { a, _ in a })
        return revision(of: s, targets: targets, current: current, pieces: pieces)
    }

    /// The same revision from what FunesCore read inside the transaction that applies the answer,
    /// so a change between the check and the apply is refused (access policy §3.6).
    static func revision(of snapshot: SuggestionSnapshot) -> String {
        revision(of: snapshot.suggestion, targets: snapshot.targets, current: snapshot.memoryVersions, pieces: snapshot.pieces)
    }

    static func revision(of s: Suggestion, targets: [SuggestionTarget], current: [UUID: Int], pieces: [Suggestion]) -> String {
        struct Ref: Encodable { var id: String, role: String, stored: Int?, current: Int }
        struct Piece: Encodable {
            var id: String, action: String, title: String, body: String, target: String?, targetVersion: Int?, targetCurrent: Int?
        }
        struct Canonical: Encodable {
            var save: String, refs: [Ref], pieces: [Piece], targetVersion: Int?
        }
        var refs = s.targetMemoryID.map { [(id: $0, role: "target", stored: s.targetMemoryVersion)] } ?? []
        refs += targets.filter { $0.memoryID != s.targetMemoryID }.map { ($0.memoryID, $0.role.rawValue, Optional($0.memoryVersion)) }
        let canonical = Canonical(
            save: CompanionApprovals.revision(of: s),
            refs: refs.map { Ref(id: $0.id.uuidString.lowercased(), role: $0.role, stored: $0.stored, current: current[$0.id] ?? -1) },
            pieces: pieces.map { Piece(id: $0.id.uuidString.lowercased(), action: $0.action.rawValue, title: $0.title, body: $0.body,
                                       target: $0.targetMemoryID?.uuidString.lowercased(), targetVersion: $0.targetMemoryVersion,
                                       targetCurrent: $0.targetMemoryID.map { current[$0] ?? -1 }) },
            targetVersion: s.targetMemoryVersion)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(canonical)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func role(_ role: SuggestionTarget.Role) -> InboxMemoryRole {
        switch role {
        case .target: .target
        case .source: .source
        case .survivor: .survivor
        }
    }

    /// The suggestion's own action with the card's choice (companion protocol §4.2), through the
    /// same per-action apply as the Mac. Keep Both is never a tidy-up proposal's, as on the Mac's
    /// card; a conflict needs its answer. One still processing is refused (`processing`) by FunesCore.
    func apply(_ params: InboxApplyParams, device: UUID, now: Date) async throws -> InboxApplied {
        guard let suggestion = try await services.suggestions.suggestion(id: params.suggestionId) else { throw VaultError.notFound }
        guard suggestion.action.appliesOnPhone else { throw VaultError.unsupportedAction }
        if let revision = params.revision, suggestion.status == .pending,
           try await Self.revision(of: suggestion, suggestions: services.suggestions, store: services.store) != revision {
            throw CompanionError(.requestChanged)
        }
        let mode: ApplyMode? = switch params.mode {
        case nil: nil
        case .replace: .replace
        case .keepBoth:
            if suggestion.origin == .consolidation { throw VaultError.unsupportedAction } else { .keepBoth }
        case .keep:
            if let id = params.keepMemoryId { .keep(id) } else { throw VaultError.unsupportedAction }
        case .bothTrue: .bothTrue
        }
        let edits = params.edits.map(Self.suggestionEdit) ?? SuggestionEdit()
        // Checked again inside the write, so an edit or reclassification after the check above
        // isn't applied unseen.
        let shown = params.revision
        let result = try await services.suggestions.apply(
            suggestionID: params.suggestionId, edits: edits, mode: mode, now: now, actor: .device(device), via: .companion,
            precondition: { snapshot in
                if let shown, Self.revision(of: snapshot) != shown { throw CompanionError(.requestChanged) }
            })
        return InboxApplied(memoryId: result.memoryID)
    }

    func reviewAgain(_ params: SuggestionID, device: UUID, now: Date) async throws -> EmptyResult {
        try await services.suggestions.reviewAgain(suggestionID: params.suggestionId, now: now)
        logRead("suggestion_reviewed_again", device: device, now: now, ids: [params.suggestionId])
        return EmptyResult()
    }

    func reject(_ params: SuggestionID, device: UUID, now: Date) async throws -> EmptyResult {
        try await services.suggestions.reject(suggestionID: params.suggestionId, now: now, actor: .device(device), via: .companion)
        return EmptyResult()
    }

    func retry(_ params: SuggestionID, device: UUID, now: Date) async throws -> EmptyResult {
        try await services.suggestions.retryProcessing(suggestionID: params.suggestionId, now: now, actor: .device(device),
                                                       via: .companion)
        return EmptyResult()
    }

    func keep(_ params: SuggestionID, device: UUID, now: Date) async throws -> EmptyResult {
        try await services.suggestions.keepAsOne(suggestionID: params.suggestionId, now: now, actor: .device(device), via: .companion)
        return EmptyResult()
    }

    func unpair(device: UUID, now: Date) async throws -> EmptyResult {
        try await services.devices.revoke(deviceID: device, now: now, actor: .device(device))
        await approvals?.forget(deviceID: device)
        return EmptyResult()
    }

    private func desk() throws(CompanionError) -> CompanionApprovals {
        guard let approvals else { throw CompanionError(.unavailable, message: "No approvals on this Mac") }
        return approvals
    }

    // MARK: Plumbing

    private func run<Call: CompanionCall>(_ call: Call.Type, _ head: CompanionRequestHead,
                                          _ body: (Call.Params) async throws -> Call.Result) async -> Data {
        do {
            let params = try head.params(Call.self)
            let result = try await body(params)
            return (try? CompanionResponse(id: head.id, result: result).encoded()) ?? Self.errorReply(id: head.id, CompanionError(.internalError))
        } catch let error as CompanionError {
            return Self.errorReply(id: head.id, error)
        } catch let error as VaultError {
            return Self.errorReply(id: head.id, Self.code(for: error))
        } catch {
            logger.error("A companion method failed")
            return Self.errorReply(id: head.id, CompanionError(.internalError))
        }
    }

    /// 10 s per call (§7): past it the phone gets `unavailable` at once, and the work goes on to
    /// its end on the Mac (a capture's receipt keeps a resend from duplicating it). With
    /// `cancelsWork` (`memories.answer`, its own deadline) the work is cancelled instead, and the
    /// reply doesn't wait for it to stop.
    func withTimeout(id: String, limit: Duration, error: CompanionError = CompanionError(.unavailable, message: "Timed out"),
                             cancelsWork: Bool = false, _ work: @escaping @Sendable () async -> Data) async -> Data {
        await withCheckedContinuation { (continuation: CheckedContinuation<Data, Never>) in
            let reply = FirstReply(continuation)
            let running = Task { reply.give(await work()) }
            reply.timer = Task {
                try? await Task.sleep(for: limit)
                guard !Task.isCancelled, reply.give(Self.errorReply(id: id, error)), cancelsWork else { return }
                running.cancel()
            }
        }
    }
    static func errorReply(id: String, _ error: CompanionError) -> Data {
        (try? CompanionResponse<EmptyResult>(id: id, error: error).encoded()) ?? Data()
    }

    static func code(for error: VaultError) -> CompanionError {
        switch error {
        case let .secretLikeContent(findings): CompanionError(.secretLikeContent, findings: findings)
        case .notFound: CompanionError(.notFound)
        case .versionConflict, .invalidState, .snapshotChanged, .revisionChanged: CompanionError(.conflict)
        case .targetChanged: CompanionError(.targetChanged)
        case .unsupportedAction: CompanionError(.unsupportedAction)
        case .processing: CompanionError(.processing)
        case .undoNeedsLater, .undoNotPossible: CompanionError(.conflict)
        case .newerSchema, .unsafeFile: CompanionError(.unavailable)
        case .unauthenticated: CompanionError(.notFound)
        case let .invalidInput(field): CompanionError(.invalidInput, message: field)
        case let .unknownCategory(key): CompanionError(.invalidInput, message: "Unknown category \(key)")
        case .noCategories, .builtinCategory, .categoryExists, .categoryInUse, .onlyAllowedCategory, .deniedCategoryInUse,
             .wouldAllowEveryCategory, .nameTaken:
            CompanionError(.invalidInput)
        }
    }

    func logRead(_ event: String, device: UUID, now: Date, ids: [UUID] = [], counts: [String: Int] = [:]) {
        services.activity.record(ActivityEvent(time: now, phase: .event, actor: .device(device), via: .companion, event: event,
                                               outcome: "ok", ids: ids, counts: counts))
    }

    private func deviceNames() async throws -> [UUID: String] {
        Dictionary(uniqueKeysWithValues: try await services.devices.devices(includingRevoked: true).map { ($0.id, $0.name) })
    }

    private func agentNames() async throws -> [UUID: String] {
        Dictionary(uniqueKeysWithValues: try await services.agents.agents(includingRemoved: true).map { ($0.id, $0.name) })
    }

    /// A search's filters as the vault reads them.
    static func filter(_ f: MemorySearchFilters?) -> MemoryFilter {
        MemoryFilter(status: status(f?.status), categoryKeys: Set(f?.categories ?? []), kinds: Set(f?.kinds ?? []),
                     sensitivities: Set(f?.sensitivities ?? []))
    }

    static func status(_ status: MemoryStatus?) -> MemoryFilter.StatusFilter {
        switch status {
        case .archived: .archived
        case .deleted: .recentlyDeleted
        case .active, nil: .active
        }
    }

    static func cursor(_ offset: Int) -> String { Base64URL.encode(Data("o:\(offset)".utf8)) }

    static func offset(from cursor: String) -> Int? {
        guard let data = Base64URL.decode(cursor), let text = String(data: data, encoding: .utf8), text.hasPrefix("o:"),
              let n = Int(text.dropFirst(2)), n >= 0 else { return nil }
        return n
    }

    static func edit(_ changes: MemoryChanges) -> MemoryEdit {
        MemoryEdit(title: changes.title, body: changes.body, kind: changes.kind, categoryKeys: changes.categories,
                   sensitivity: changes.sensitivity, expiresAt: changes.expiresAt)
    }

    static func suggestionEdit(_ changes: MemoryChanges) -> SuggestionEdit {
        SuggestionEdit(title: changes.title, body: changes.body, kind: changes.kind, categoryKeys: changes.categories,
                       sensitivity: changes.sensitivity, expiresAt: changes.expiresAt)
    }

    static func label(_ actor: String, devices: [UUID: String], agents: [UUID: String]) -> String {
        let parts = actor.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return actor == "user" ? "You" : actor == "system" ? "Funes" : actor }
        switch parts[0] {
        case "device": return devices[id] ?? "iPhone"
        case "agent": return agents[id] ?? "Agent"
        case "import": return "Import"
        default: return actor
        }
    }

    static func sourceLabel(_ s: Suggestion, devices: [UUID: String], agents: [UUID: String]) -> String {
        switch s.origin {
        case .agent: s.agentID.flatMap { agents[$0] } ?? "Agent"
        case .captureIPhone: s.deviceID.flatMap { devices[$0] } ?? "iPhone"
        case .captureMac: "Mac"
        case .import: "Import"
        case .seedQuestion: "A Few Questions"
        case .consolidation: "Funes"
        }
    }
}

extension AnswerLocality {
    init(_ locality: Locality) {
        switch locality {
        case .onDevice: self = .onDevice
        case .localServer: self = .localServer
        case .appleCloud: self = .appleCloud
        case .cloud: self = .cloud
        }
    }
}

/// Resumes a call's reply once: with the work's result or the deadline's error, whichever comes
/// first. The work finishing first stops the deadline's timer.
private final class FirstReply: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, Never>?
    private var pendingTimer: Task<Void, Never>?

    init(_ continuation: CheckedContinuation<Data, Never>) { self.continuation = continuation }

    var timer: Task<Void, Never>? {
        get { lock.withLock { pendingTimer } }
        set {
            // Set after the work started: if it's already done, the timer goes at once.
            let done = lock.withLock { () -> Bool in
                pendingTimer = newValue
                return continuation == nil
            }
            if done { newValue?.cancel() }
        }
    }

    /// True for the first reply, which is the one sent.
    @discardableResult
    func give(_ data: Data) -> Bool {
        let (first, timer) = lock.withLock { () -> (CheckedContinuation<Data, Never>?, Task<Void, Never>?) in
            defer { continuation = nil }
            return (continuation, pendingTimer)
        }
        guard let first else { return false }
        first.resume(returning: data)
        timer?.cancel()
        return true
    }
}
