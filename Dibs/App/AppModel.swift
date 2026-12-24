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
    private(set) var board: BoardStore? {
        // Undo mustn't reach into a project that's no longer on screen.
        didSet { if board !== oldValue { oldValue?.undoManager?.removeAllActions() } }
    }
    /// Whether the form for a new task is open.
    var isCreating = false

    private var service: (any BoardService)?
    private let tokens: TokenStore
    private let cache: SnapshotCache
    private let defaults: UserDefaults

    private enum Key {
        static let viewer = "viewer", projects = "projects", project = "project", organization = "organization"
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
        if let token = tokens.load() {
            begin(GitHubService(client: GraphQLClient(token: token), organization: defaults.string(forKey: Key.organization)))
        }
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

    enum SignInProblem: LocalizedError, Equatable {
        case needsOrganization
        case noProjects(String)

        var errorDescription: String? {
            switch self {
            case .needsOrganization: "Enter the organization this token is for."
            case .noProjects(let organization):
                """
                No open projects found in \(organization). Check the spelling, and that the token has \(organization) as its resource owner. \
                Some organizations also have to approve a token before it works.
                """
            }
        }
    }

    /// Checks the token with GitHub before keeping it.
    /// - Parameter organization: Needed for a fine-grained token, and not used for any other.
    func signIn(token: String, organization: String = "") async throws {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = organization.trimmingCharacters(in: .whitespacesAndNewlines)
        let isFineGrained = AccessToken.isFineGrained(token)
        if isFineGrained, name.isEmpty { throw SignInProblem.needsOrganization }

        let service = GitHubService(client: GraphQLClient(token: token), organization: isFineGrained ? name : nil)
        let (viewer, projects) = try await service.projects()
        if isFineGrained, projects.isEmpty { throw SignInProblem.noProjects(name) }
        try tokens.save(token)
        defaults.set(service.organization, forKey: Key.organization)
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
            for key in [Key.viewer, Key.projects, Key.project, Key.organization] { defaults.removeObject(forKey: key) }
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(BoardStore.draftsKey) { defaults.removeObject(forKey: key) }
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
