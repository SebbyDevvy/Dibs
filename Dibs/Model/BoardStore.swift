import Foundation
import Observation

/// One project on screen: its cards, the view they're shown in, and changes on their way to GitHub.
@Observable
final class BoardStore {
    struct Notice: Equatable, Identifiable {
        enum Tone { case info, problem }
        let id = UUID()
        var tone: Tone
        var text: String
    }

    /// Someone changed the description on GitHub while it was being edited here.
    struct BodyConflict: Error, Equatable { var current: String }

    fileprivate struct Pending {
        enum Change {
            case edit(Edit, undo: Edit)
            case move(after: String?)
        }
        let id = UUID()
        let cardID: String
        var change: Change
        var isSaved = false
    }

    let projectID: String
    let service: any BoardService
    let viewer: Person?

    private(set) var snapshot: Snapshot?
    private(set) var isRefreshing = false
    private(set) var loadError: String?
    /// How long to wait before looking for changes again. Longer once GitHub's hourly limit is used up.
    private(set) var refreshDelay = BoardStore.usualDelay
    static let usualDelay = Duration.seconds(120)
    private(set) var needsSignIn = false
    var notice: Notice?

    /// The view on screen. A copy, so changes made here don't touch the one saved on GitHub.
    var view = SavedView(id: "", name: "", layout: .board)
    var facets = Facets()
    var search = ""
    var openCardID: String?
    private var newCardID: String?

    private(set) var details: [String: CardDetail] = [:]
    /// Comments being written, by card id. Kept until they're sent, also when the card or the app is closed.
    var commentDrafts: [String: String] = [:] {
        didSet { defaults?.set(commentDrafts, forKey: Self.draftsKey + projectID) }
    }
    static let draftsKey = "comments."
    private var repositoryInfo: [String: RepositoryInfo] = [:]

    private let cache: SnapshotCache?
    private let defaults: UserDefaults?
    private let now: () -> Date
    /// Changes a refresh may not have seen yet, oldest first.
    private var pending: [Pending] = []
    private var lastSave: Task<Void, Never>?
    private var lastFullLoad: Date?

    init(
        projectID: String, service: any BoardService, viewer: Person? = nil,
        cache: SnapshotCache? = nil, defaults: UserDefaults? = nil, now: @escaping () -> Date = { .now }
    ) {
        self.projectID = projectID
        self.service = service
        self.viewer = viewer
        self.cache = cache
        self.defaults = defaults
        self.now = now
        commentDrafts = defaults?.dictionary(forKey: Self.draftsKey + projectID) as? [String: String] ?? [:]
        if let saved = cache?.load(projectID) { show(saved) }
    }

    // MARK: Reading

    var project: Project? { snapshot?.project }
    var cards: [Card] { snapshot?.cards ?? [] }
    var today: CalendarDay { CalendarDay(now()) }

    func card(_ id: String?) -> Card? { cards.first { $0.id == id } }

    /// The card for an issue, if it's on this project.
    func card(contentID: String?) -> Card? { contentID.flatMap { id in cards.first { $0.contentID == id } } }

    var fullFilter: String { [view.filter, facets.filter, search].filter { !$0.isEmpty }.joined(separator: " ") }

    /// Cards that pass every filter, in the view's order.
    var visibleCards: [Card] {
        guard let project else { return [] }
        let context = FilterQuery.Context(project: project, today: today, viewer: viewer?.login)
        // Kept apart so an unfinished bracket or quote in one can't swallow the next.
        let queries = [view.filter, facets.filter, search].filter { !$0.isEmpty }.map(FilterQuery.init)
        let found = cards.filter { card in queries.allSatisfy { $0.matches(card, context) } }
        return Grouping.sort(found, by: view.sort, in: project)
    }

    func count(in view: SavedView) -> Int {
        guard let project else { return 0 }
        let query = FilterQuery(view.filter)
        let context = FilterQuery.Context(project: project, today: today, viewer: viewer?.login)
        return cards.count { query.matches($0, context) }
    }

    var columnField: Field? { project.flatMap { $0.field(view.columnFieldID) ?? $0.statusField } }
    var groupField: Field? { project?.field(view.groupFieldID) }
    var availableFacets: [Facets.Facet] { project.map { Facets.available(in: $0, cards: cards, viewer: viewer?.login) } ?? [] }

    func summary(of iteration: Iteration) -> SprintSummary {
        let field = project?.iterationField
        return SprintSummary(cards.filter { $0.iteration(in: field)?.id == iteration.id }, estimate: project?.estimateField)
    }

    // MARK: Views

    private var viewKey: String { "view.\(projectID)" }

    var savedView: SavedView? { project?.allViews.first { $0.id == view.id } }
    var isViewChanged: Bool { savedView.map { $0 != view } ?? false }
    var isFiltering: Bool { !facets.isEmpty || !search.isEmpty }

    func open(_ view: SavedView) {
        self.view = view
        facets = Facets()
        search = ""
        defaults?.set(view.id, forKey: viewKey)
    }

    func resetView() { if let savedView { open(savedView) } }

    func saveView(named name: String) async {
        guard let project else { return }
        let old = Set(project.views.map(\.id))
        let filter = [view.filter, facets.filter].filter { !$0.isEmpty }.joined(separator: " ")
        do {
            try await service.createView(name: name, layout: view.layout, filter: filter, projectID: projectID)
            await refresh()
            if let new = self.project?.views.first(where: { !old.contains($0.id) }) { open(new) }
        } catch {
            report("Couldn't save the view.", error)
        }
    }

    // MARK: Refreshing

    /// - Parameter everything: Loads all cards again instead of only what changed.
    func refresh(everything: Bool = false) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        // GitHub already has these, so the reply will include them.
        let included = Set(pending.filter(\.isSaved).map(\.id))
        do {
            let fresh = try await load(everything: everything)
            pending.removeAll { included.contains($0.id) }
            show(fresh)
            loadError = nil
            needsSignIn = false
            refreshDelay = Self.usualDelay
            saveCache()
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            loadError = error.localizedDescription
            needsSignIn = error as? GitHubError == .signedOut
            refreshDelay = Self.usualDelay
            if case .rateLimited(let reset) = error as? GitHubError {
                // Without a time, five minutes. Never more than the hour the limit lasts.
                let wait = reset?.timeIntervalSince(now()) ?? 300
                refreshDelay = max(Self.usualDelay, .seconds(min(wait, 3600)))
            }
        }
    }

    private func load(everything: Bool) async throws -> Snapshot {
        // Asking only for changes can't show a new card order, so load everything now and then.
        let isRecent = lastFullLoad.map { now().timeIntervalSince($0) < 1800 } ?? false
        if !everything, isRecent, let snapshot, let updated = try await service.update(snapshot) { return updated }

        let isFirst = snapshot == nil
        let started = now()
        let fresh = try await service.load(projectID: projectID) { [weak self] partial in
            if isFirst { await self?.show(partial) }
        }
        lastFullLoad = started
        return fresh
    }

    private func show(_ fresh: Snapshot) {
        let wasUnchanged = !isViewChanged
        var fresh = fresh
        // The reply may predate these, so keep them on screen.
        for item in pending { fresh.apply(item.change.asShown, to: item.cardID) }
        snapshot = fresh

        if view.id.isEmpty {
            let saved = defaults?.string(forKey: viewKey)
            view = fresh.project.allViews.first { $0.id == saved } ?? fresh.project.allViews[0]
        } else if wasUnchanged, let savedView {
            view = savedView
        }
    }

    private func saveCache() {
        guard let cache, let snapshot else { return }
        Task.detached(priority: .utility) { cache.save(snapshot) }
    }

    // MARK: Editing

    /// Shows the change right away and saves it. If GitHub refuses, the card goes back and says why.
    func apply(_ edit: Edit, to cardID: String) {
        guard let project, let card = card(cardID), edit.isAllowed(on: card, in: project) else { return }
        let undo = edit.reversed(on: card)
        guard edit != undo else { return }
        enqueue(Pending(cardID: cardID, change: .edit(edit, undo: undo))) { [service] in
            try await service.save(edit, card: card, project: project)
        }
    }

    /// Puts a card right after another one, or first when `after` is nil.
    func move(_ cardID: String, after: String?) {
        guard let project, project.canEdit, cardID != after, card(cardID) != nil else { return }
        guard position(before: cardID) != after else { return }
        enqueue(Pending(cardID: cardID, change: .move(after: after))) { [service] in
            try await service.move(cardID: cardID, after: after, projectID: project.id)
        }
    }

    private func position(before cardID: String) -> String? {
        guard let index = cards.firstIndex(where: { $0.id == cardID }), index > 0 else { return nil }
        return cards[index - 1].id
    }

    /// Moves a card into a column, and above another card there when `before` is given.
    func drop(_ cardID: String, in group: CardGroup, by field: Field?, before: String? = nil) {
        guard let card = card(cardID), let field else { return }
        switch group.value {
        case .field(let value): apply(.field(field.id, value), to: cardID)
        case .type(let type): apply(.type(type), to: cardID)
        case .assignee(let person):
            // Keep the others when moving between people, unless it's the "Unassigned" column.
            let others = person == nil ? [] : card.assignees
            apply(.assignees(others.filter { $0.id != person?.id } + [person].compactMap(\.self)), to: cardID)
        case .fixed: break
        }
        // A sorted view decides the order itself.
        guard view.sort.isEmpty, let before, before != cardID else { return }
        let others = cards.filter { $0.id != cardID }
        guard let index = others.firstIndex(where: { $0.id == before }) else { return }
        move(cardID, after: index > 0 ? others[index - 1].id : nil)
    }

    private func enqueue(_ item: Pending, save: @escaping () async throws -> Void) {
        pending.append(item)
        snapshot?.apply(item.change.asShown, to: item.cardID)
        // One at a time, so two quick changes reach GitHub in the order they were made.
        let previous = lastSave
        lastSave = Task {
            await previous?.value
            do {
                try await save()
                if let index = pending.firstIndex(where: { $0.id == item.id }) { pending[index].isSaved = true }
                saveCache()
            } catch {
                undoFailed(item.id, error)
            }
        }
    }

    func waitForSaves() async { await lastSave?.value }

    private func undoFailed(_ id: UUID, _ error: any Error) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        let failed = pending.remove(at: index)
        let card = card(failed.cardID)
        let name = card?.number.map { "#\($0)" } ?? "the card"
        switch failed.change {
        case .move:
            lastFullLoad = nil
            report("Couldn't move \(name).", error)
        case .edit(let edit, let undo):
            let later = pending.indices.first { index in
                guard pending[index].cardID == failed.cardID, case .edit(let other, _) = pending[index].change else { return false }
                return other.part == edit.part
            }
            if let later, case .edit(let newer, _) = pending[later].change {
                // A newer change is on screen. It now falls back to what came before this one.
                pending[later].change = .edit(newer, undo: undo)
            } else {
                snapshot?.apply(.edit(undo), to: failed.cardID)
            }
            report("Couldn't change \(name), so it's back as it was.", error)
        }
    }

    private func report(_ text: String, _ error: any Error) {
        notice = Notice(tone: .problem, text: "\(text) \(error.localizedDescription)")
    }

    // MARK: One card

    func loadDetail(of card: Card) async throws -> CardDetail {
        let detail = try await service.detail(of: card)
        details[card.id] = detail
        return detail
    }

    /// Saves a description, unless someone changed it on GitHub since `original` was loaded.
    func saveBody(_ body: String, of card: Card, replacing original: String) async throws {
        let current = try await service.body(of: card)
        guard current.normalizedLines == original.normalizedLines else { throw BodyConflict(current: current) }
        try await service.saveBody(body, of: card)
        details[card.id]?.body = body
    }

    func addComment(_ body: String, to card: Card) async throws {
        try await service.addComment(body, to: card)
        // Anything typed while it was being sent stays.
        if commentDrafts[card.id] == body { commentDrafts[card.id] = nil }
        _ = try? await loadDetail(of: card)
    }

    func editComment(_ id: String, body: String, on card: Card) async throws {
        try await service.editComment(id: id, body: body)
        _ = try? await loadDetail(of: card)
    }

    func deleteComment(_ id: String, on card: Card) async throws {
        try await service.deleteComment(id: id)
        details[card.id]?.comments.removeAll { $0.id == id }
    }

    func repository(_ name: String) async throws -> RepositoryInfo {
        if let known = repositoryInfo[name] { return known }
        let info = try await service.repository(name)
        repositoryInfo[name] = info
        return info
    }

    func create(_ new: NewCard) async throws {
        guard let project else { return }
        let created = try await service.create(new, in: project)
        let card = created.card
        if self.card(card.id) == nil { snapshot?.cards.append(card) }
        saveCache()
        newCardID = card.id
        if let problem = created.problem {
            report("The task was made, but without \(created.unsavedFields.formatted(.list(type: .and))).", problem)
        }
    }

    /// Opens the card that was just made. Called once its form is gone, because iPhone can't show the card while a sheet is closing.
    func openNewCard() {
        guard let id = newCardID else { return }
        newCardID = nil
        openCardID = id
    }

    func archive(_ cardID: String) async {
        do {
            try await service.archive(cardID: cardID, projectID: projectID)
            snapshot?.cards.removeAll { $0.id == cardID }
            if openCardID == cardID { openCardID = nil }
            saveCache()
        } catch {
            report("Couldn't archive the card.", error)
        }
    }
}

private extension String {
    /// GitHub's website saves Windows line endings, which look the same but don't compare equal.
    var normalizedLines: String { replacing("\r\n", with: "\n") }
}

private extension BoardStore.Pending.Change {
    var asShown: Snapshot.Change {
        switch self {
        case .edit(let edit, _): .edit(edit)
        case .move(let after): .move(after: after)
        }
    }
}

nonisolated extension Snapshot {
    enum Change: Sendable { case edit(Edit), move(after: String?) }

    mutating func apply(_ change: Change, to cardID: String) {
        guard let index = cards.firstIndex(where: { $0.id == cardID }) else { return }
        switch change {
        case .edit(let edit): edit.apply(to: &cards[index])
        case .move(let after):
            let card = cards.remove(at: index)
            let target = after.flatMap { after in cards.firstIndex { $0.id == after }.map { $0 + 1 } }
            cards.insert(card, at: after == nil ? 0 : target ?? min(index, cards.count))
        }
    }
}
