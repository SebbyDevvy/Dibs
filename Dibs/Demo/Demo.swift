import Foundation

/// A made-up project that lives in memory, for trying the app without an account, for previews and for tests.
actor DemoService: BoardService {
    nonisolated static let viewer = Person(id: "u1", login: "robin", name: "Robin Vale")
    nonisolated static let summary = ProjectSummary(id: "demo", title: "Trailhead", owner: "demo", number: 1)

    private var snapshot: Snapshot
    private var archived: [Card] = []
    private var bodies: [String: String]
    private var comments: [String: [CardDetail.Comment]]
    private var nextNumber = 200
    /// Set by tests to make the next change fail.
    private var failure: (any Error)?
    private var loadFailure: (any Error)?
    private var addFailure: (any Error)?
    /// Issues that were made but never reached the project.
    private(set) var looseIssues: [String] = []

    init(today: CalendarDay = CalendarDay(.now)) {
        snapshot = Demo.snapshot(today: today)
        bodies = [:]
        comments = [:]
        for card in snapshot.cards { bodies[card.id] = Demo.body(card) }
        if let first = snapshot.cards.first(where: { $0.number == 118 }) {
            comments[first.id] = Demo.comments
        }
    }

    func failNextChange(_ error: any Error) { failure = error }
    /// The next new task gets its issue, but isn't added to the project.
    func failNextAdd(_ error: any Error) { addFailure = error }
    func failNextLoad(_ error: any Error) { loadFailure = error }

    private func checkLoad() throws {
        defer { loadFailure = nil }
        if let loadFailure { throw loadFailure }
    }

    private func change() async throws {
        try await Task.sleep(for: .milliseconds(5))
        if let failure {
            self.failure = nil
            throw failure
        }
    }

    func projects() -> (viewer: Person, projects: [ProjectSummary]) { (Self.viewer, [Self.summary]) }

    func load(projectID: String, partial: @escaping @Sendable (Snapshot) async -> Void) async throws -> Snapshot {
        try checkLoad()
        return snapshot
    }

    func update(_ snapshot: Snapshot) throws -> Snapshot? {
        try checkLoad()
        return self.snapshot
    }

    func detail(of card: Card) -> CardDetail {
        let children = snapshot.cards.filter { $0.parent?.id == card.contentID }
        return CardDetail(
            body: bodies[card.id] ?? "", html: "", author: Self.viewer, canEdit: true, comments: comments[card.id] ?? [],
            subIssues: children.map { .init(id: $0.contentID ?? "", number: $0.number ?? 0, title: $0.title, isOpen: $0.isOpen, url: Demo.url) }
        )
    }

    func body(of card: Card) -> String { bodies[card.id] ?? "" }

    func saveBody(_ body: String, of card: Card) async throws {
        try await change()
        bodies[card.id] = body
    }

    func save(_ edit: Edit, card: Card, project: Project) async throws {
        try await change()
        snapshot.apply(.edit(edit), to: card.id)
    }

    func move(cardID: String, after: String?, projectID: String) async throws {
        try await change()
        snapshot.apply(.move(after: after), to: cardID)
    }

    func repositories() -> [String] { [Demo.repository] }

    func repository(_ name: String) -> RepositoryInfo {
        RepositoryInfo(id: "repo", name: name, labels: Demo.labels, people: Demo.people, types: Demo.types)
    }

    func create(_ new: NewCard, in project: Project) async throws -> CreatedCard {
        try await change()
        if new.made == nil { nextNumber += 1 }
        if let addFailure {
            self.addFailure = nil
            looseIssues.append("content\(nextNumber)")
            throw UnfinishedCard(made: .issue("content\(nextNumber)"), reason: addFailure)
        }
        looseIssues.removeAll { new.made == .issue($0) }
        let isDraft = new.repository == nil
        let card = Card(
            id: "new\(nextNumber)", contentID: "content\(nextNumber)", kind: isDraft ? .draft : .issue, number: isDraft ? nil : nextNumber,
            title: new.title, url: isDraft ? nil : Demo.url, type: new.type, repository: new.repository?.name, labels: new.labels,
            assignees: new.assignees, created: .now, updated: .now, values: new.values
        )
        snapshot.cards.append(card)
        bodies[card.id] = new.body
        return CreatedCard(card: card)
    }

    func archive(cardID: String, projectID: String) async throws {
        try await change()
        archived += snapshot.cards.filter { $0.id == cardID }
        snapshot.cards.removeAll { $0.id == cardID }
    }

    func unarchive(cardID: String, projectID: String) async throws {
        try await change()
        snapshot.cards += archived.filter { $0.id == cardID }
        archived.removeAll { $0.id == cardID }
    }

    func addComment(_ body: String, to card: Card) async throws {
        try await change()
        nextNumber += 1
        comments[card.id, default: []].append(
            .init(id: "comment\(nextNumber)", author: Self.viewer, body: body, html: "", created: .now, canEdit: true)
        )
    }

    func editComment(id: String, body: String) async throws {
        try await change()
        for (card, list) in comments {
            if let index = list.firstIndex(where: { $0.id == id }) { comments[card]?[index].body = body }
        }
    }

    func deleteComment(id: String) async throws {
        try await change()
        for card in comments.keys { comments[card]?.removeAll { $0.id == id } }
    }

    func createView(name: String, layout: SavedView.Layout, filter: String, projectID: String) async throws {
        try await change()
        nextNumber += 1
        snapshot.project.views.append(SavedView(id: "view\(nextNumber)", name: name, layout: layout, filter: filter))
    }
}

nonisolated enum Demo {
    static let repository = "demo/trailhead"
    static let url = URL(string: "https://github.com/features/issues")!

    static let people = [
        Person(id: "u1", login: "robin", name: "Robin Vale"), Person(id: "u2", login: "sam", name: "Sam Okoro"),
        Person(id: "u3", login: "noor", name: "Noor Haddad"),
    ]
    static let labels = [
        CardLabel(id: "l1", name: "design", color: "d4a5ff"), CardLabel(id: "l2", name: "offline", color: "0e8a16"),
        CardLabel(id: "l3", name: "maps", color: "1d76db"), CardLabel(id: "l4", name: "good first issue", color: "7057ff"),
    ]
    static let types = [
        IssueType(id: "t1", name: "Task", color: "YELLOW"), IssueType(id: "t2", name: "Bug", color: "RED"),
        IssueType(id: "t3", name: "Feature", color: "BLUE"),
    ]

    static let statuses = [
        FieldOption(id: "s1", name: "Backlog", color: "GRAY"), FieldOption(id: "s2", name: "Ready", color: "BLUE"),
        FieldOption(id: "s3", name: "In progress", color: "YELLOW"), FieldOption(id: "s4", name: "In review", color: "PURPLE"),
        FieldOption(id: "s5", name: "Done", color: "GREEN"),
    ]
    static let priorities = [
        FieldOption(id: "p1", name: "High", color: "RED"), FieldOption(id: "p2", name: "Medium", color: "ORANGE"),
        FieldOption(id: "p3", name: "Low", color: "GRAY"),
    ]

    static func project(today: CalendarDay) -> Project {
        let first = today.adding(days: -33)
        let iterations = (0..<6).map { Iteration(id: "i\($0)", title: "Sprint \($0 + 1)", start: first.adding(days: $0 * 14), days: 14) }
        return Project(
            id: "demo", title: "Trailhead", owner: "demo", number: 1, url: url, canEdit: true,
            fields: [
                Field(id: "title", name: "Title", kind: .title), Field(id: "assignees", name: "Assignees", kind: .assignees),
                Field(id: "status", name: "Status", kind: .singleSelect(statuses)),
                Field(id: "priority", name: "Priority", kind: .singleSelect(priorities)),
                Field(id: "sprint", name: "Sprint", kind: .iteration(iterations)),
                Field(id: "estimate", name: "Estimate", kind: .number),
                Field(id: "start", name: "Start date", kind: .date), Field(id: "target", name: "Target date", kind: .date),
                Field(id: "labels", name: "Labels", kind: .labels), Field(id: "type", name: "Type", kind: .type),
                Field(id: "parent", name: "Parent issue", kind: .parent),
                Field(id: "subissues", name: "Sub-issues progress", kind: .subIssues),
            ],
            views: [
                SavedView(id: "v1", name: "This sprint", layout: .board, filter: "sprint:@current", columnFieldID: "status"),
                SavedView(id: "v2", name: "By priority", layout: .table, filter: "is:open", groupFieldID: "priority",
                          visibleFieldIDs: ["title", "status", "sprint", "estimate", "assignees", "labels"]),
            ],
            repositories: [repository]
        )
    }

    static func snapshot(today: CalendarDay) -> Snapshot {
        // number, title, type, status, priority, sprint, estimate, person, label, parent
        typealias Row = (Int, String, Int, Int, Int, Int?, Double?, Int?, Int?, Int?)
        let rows: [Row] = [
            (101, "Hike without a signal", 2, 2, 0, nil, nil, 0, 1, nil),
            (102, "Share a trip with friends", 2, 1, 1, nil, nil, 1, nil, nil),
            (103, "Trail conditions from the community", 2, 0, 2, nil, nil, nil, nil, nil),
            (110, "Pick the area to download", 0, 4, 0, 0, 5, 0, 2, 101),
            (111, "Compress map tiles", 0, 4, 1, 1, 8, 1, 2, 101),
            (112, "Resume a download after losing the connection", 0, 4, 0, 1, 3, 0, 1, 101),
            (113, "Crash when the storage is full", 1, 4, 0, 2, 2, 2, 1, 101),
            (114, "Show how much space each map uses", 0, 3, 1, 2, 3, 0, 1, 101),
            (115, "Search inside downloaded maps", 0, 2, 0, 2, 5, 1, 2, 101),
            (116, "Battery saver for long hikes", 0, 1, 1, 2, 5, 2, 1, 101),
            (117, "Elevation chart jumps on short trails", 1, 2, 1, 2, 2, 0, nil, nil),
            (118, "Trip summary card", 0, 3, 1, 2, 3, 2, 0, 102),
            (119, "Invite someone with a link", 0, 1, 1, 3, 5, 1, nil, 102),
            (120, "Choose what friends can see", 0, 1, 0, 3, 3, nil, 0, 102),
            (121, "See friends on the map", 0, 0, 1, 4, 8, nil, 2, 102),
            (122, "Report a fallen tree", 0, 0, 2, 4, 3, nil, 3, 103),
            (123, "Photos in condition reports", 0, 0, 2, nil, 5, nil, nil, 103),
            (124, "Miles and kilometers mixed on the share card", 1, 0, 1, nil, 1, nil, 3, nil),
            (125, "Larger text cuts off trail names", 1, 1, 0, 3, 2, 2, 0, nil),
        ]
        let titles = Dictionary(uniqueKeysWithValues: rows.map { ($0.0, $0.1) })
        let project = project(today: today)
        let sprints = project.iterationField?.iterations ?? []
        let cards = rows.map { row -> Card in
            let children = rows.filter { $0.9 == row.0 }
            var values: [String: FieldValue] = ["status": .option(statuses[row.3].id), "priority": .option(priorities[row.4].id)]
            if let sprint = row.5 { values["sprint"] = .iteration("i\(sprint)") }
            if let estimate = row.6 { values["estimate"] = .number(estimate) }
            if row.0 == 101 { values["start"] = .date(today.adding(days: -33)); values["target"] = .date(today.adding(days: 8)) }
            if row.0 == 102 { values["start"] = .date(today.adding(days: -5)); values["target"] = .date(today.adding(days: 36)) }
            // Work for a sprint is written up before it starts and closed part of the way through, and a bug turns up
            // once it's under way. That gives Insights lines that go somewhere.
            let sprint = row.5.map { sprints[$0] }
            let isLate = row.2 == 1 && sprint.map { $0.start.adding(days: 2) <= today } == true
            let made = sprint.map { $0.start.adding(days: isLate ? 2 : -2 - row.0 % 5) } ?? today.adding(days: -40 + row.0 % 40)
            let closed = sprint.map { min($0.start.adding(days: 2 + row.0 % 3), today) } ?? made
            let date = (row.3 == 4 ? closed : made).localDate
            return Card(
                id: "card\(row.0)", contentID: "issue\(row.0)", kind: .issue, number: row.0, title: row.1,
                state: row.3 == 4 ? .completed : .open, url: url, type: types[row.2], repository: repository,
                labels: row.8.map { [labels[$0]] } ?? [], assignees: row.7.map { [people[$0]] } ?? [],
                parent: row.9.map { Card.Parent(id: "issue\($0)", number: $0, title: titles[$0] ?? "") },
                subIssues: children.count, subIssuesDone: children.count { $0.3 == 4 },
                pullRequests: row.3 == 3 ? [.init(number: row.0 + 60, url: url, state: .open, isDraft: false)] : [],
                commentCount: row.0 == 118 ? 2 : 0, created: made.localDate, updated: date, closed: row.3 == 4 ? date : nil, values: values
            )
        }
        return Snapshot(project: project, cards: cards, loadedAt: .now)
    }

    static func body(_ card: Card) -> String {
        guard card.number == 118 else {
            return "\(card.title), so a hiker can rely on it **away from a signal**.\n\n### Done when\n\n- [x] Agreed on the design\n- [ ] Works on a small phone\n- [ ] Covered by a test"
        }
        return """
        A card you can send after a hike, with the route, distance and one photo.

        > [!NOTE]
        > It has to look right in a message *before* anyone opens it.

        ### Done when

        - [x] Route drawn from the recorded track
        - [x] Distance and climb in the hiker's own units
        - [ ] Works without a photo
          - [ ] Shows the elevation chart instead
        - [ ] Reads well with larger text

        ### Sizes

        | Where | Width | Height |
        | --- | ---: | ---: |
        | Message | 600 | 400 |
        | Story | 1080 | 1920 |

        ```swift
        let card = TripCard(trip: trip, size: .message)
        ```

        Follows the palette from #101. See the [share sheet guide](https://developer.apple.com/design/human-interface-guidelines/activity-views).
        """
    }

    static let comments = [
        CardDetail.Comment(id: "c1", author: people[1], body: "Can the route line be **thicker**? It disappears on a phone.", html: "",
                           created: .now.addingTimeInterval(-90_000), canEdit: false),
        CardDetail.Comment(id: "c2", author: people[0], body: "Done. It's `6pt` now, with a white outline.", html: "",
                           created: .now.addingTimeInterval(-7_200), canEdit: true),
    ]
}
