import Foundation
import Observation

/// Who is signed in and which project is open.
@Observable
final class AppModel {
    enum Account { case signedOut, gitHub, demo }

    private(set) var account = Account.signedOut
    private(set) var viewer: Person?
    private(set) var projects: [ProjectSummary] = []
    private(set) var projectsError: String?
    private(set) var isLoadingProjects = false
    private(set) var board: BoardStore?
    /// Whether the form for a new task is open.
    var isCreating = false

    private var service: (any BoardService)?
    private let tokens: TokenStore
    private let cache: SnapshotCache
    private let defaults: UserDefaults

    private enum Key {
        static let viewer = "viewer", projects = "projects", project = "project"
    }

    init(tokens: TokenStore = TokenStore(), cache: SnapshotCache = .standard, defaults: UserDefaults = .standard) {
        self.tokens = tokens
        self.cache = cache
        self.defaults = defaults
        restore()
    }

    private func restore() {
        #if DEBUG
        if let endpoint = AppConfig.developmentEndpoint {
            begin(GitHubService(client: GraphQLClient(token: "development", endpoint: endpoint)))
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--demo") { return startDemo() }
        #endif
        if let token = tokens.load() { begin(GitHubService(client: GraphQLClient(token: token))) }
    }

    /// Shows what was on screen last time. The network fills in the rest.
    private func begin(_ service: any BoardService) {
        self.service = service
        account = .gitHub
        viewer = read(Key.viewer)
        projects = read(Key.projects) ?? []
        if let id = defaults.string(forKey: Key.project) { open(projectID: id) }
    }

    // MARK: Signing in

    /// Checks the token with GitHub before keeping it.
    func signIn(token: String) async throws {
        let service = GitHubService(client: GraphQLClient(token: token.trimmingCharacters(in: .whitespacesAndNewlines)))
        let (viewer, projects) = try await service.projects()
        try tokens.save(service.client.token)
        begin(service)
        show(viewer, projects)
    }

    func startDemo() {
        account = .demo
        let demo = DemoService()
        service = demo
        viewer = DemoService.viewer
        projects = [DemoService.summary]
        board = BoardStore(projectID: DemoService.summary.id, service: demo, viewer: DemoService.viewer)
    }

    func signOut() {
        if account == .gitHub {
            tokens.delete()
            cache.deleteAll()
            for key in [Key.viewer, Key.projects, Key.project] { defaults.removeObject(forKey: key) }
        }
        account = .signedOut
        (service, viewer, board, projects, projectsError) = (nil, nil, nil, [], nil)
    }

    // MARK: Projects

    func loadProjects() async {
        guard let service, account == .gitHub, !isLoadingProjects else { return }
        isLoadingProjects = true
        defer { isLoadingProjects = false }
        do {
            let (viewer, projects) = try await service.projects()
            show(viewer, projects)
        } catch {
            projectsError = error.localizedDescription
        }
    }

    private func show(_ viewer: Person, _ projects: [ProjectSummary]) {
        self.viewer = viewer
        self.projects = projects
        projectsError = nil
        write(viewer, Key.viewer)
        write(projects, Key.projects)
        // With a single project there's nothing to choose.
        if board == nil, projects.count == 1 { open(projectID: projects[0].id) }
    }

    func open(projectID: String) {
        guard let service, board?.projectID != projectID else { return }
        board = BoardStore(
            projectID: projectID, service: service, viewer: viewer,
            cache: account == .demo ? nil : cache, defaults: account == .demo ? nil : defaults
        )
        if account == .gitHub { defaults.set(projectID, forKey: Key.project) }
    }

    private func read<Value: Decodable>(_ key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func write(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
