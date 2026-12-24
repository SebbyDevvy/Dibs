import Foundation

/// Everything the app asks of a backend. GitHub is the real one, and `DemoService` is a made-up one for
/// trying the app and for tests. Another tracker could be added by writing one more of these.
nonisolated protocol BoardService: Sendable {
    func projects() async throws -> (viewer: Person, projects: [ProjectSummary])
    /// - Parameter partial: Called with the cards loaded so far, so a large project shows something early.
    func load(projectID: String, partial: @escaping @Sendable (Snapshot) async -> Void) async throws -> Snapshot
    /// Cards changed since `snapshot`, merged into it, or nil when only a full load can be trusted.
    func update(_ snapshot: Snapshot) async throws -> Snapshot?

    func detail(of card: Card) async throws -> CardDetail
    func body(of card: Card) async throws -> String
    func saveBody(_ body: String, of card: Card) async throws
    /// - Parameter card: The card as it was before the edit.
    func save(_ edit: Edit, card: Card, project: Project) async throws
    /// Puts a card right after another, or first when `after` is nil.
    func move(cardID: String, after: String?, projectID: String) async throws

    func repositories() async throws -> [String]
    func repository(_ name: String) async throws -> RepositoryInfo
    /// Throws `UnfinishedCard` when something was made but isn't a usable card yet.
    func create(_ new: NewCard, in project: Project) async throws -> CreatedCard
    func archive(cardID: String, projectID: String) async throws
    func unarchive(cardID: String, projectID: String) async throws

    func addComment(_ body: String, to card: Card) async throws
    func editComment(id: String, body: String) async throws
    func deleteComment(id: String) async throws

    func createView(name: String, layout: SavedView.Layout, filter: String, projectID: String) async throws
}
