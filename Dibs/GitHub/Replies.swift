import Foundation

// The shapes of GitHub's replies, and how each becomes the app's own model.

/// GitHub leaves a null in a list for anything the account can't see.
nonisolated struct Nodes<Node: Decodable>: Decodable {
    var nodes: [Node]
    var totalCount: Int?

    private enum CodingKeys: CodingKey { case nodes, totalCount }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        nodes = try container.decodeIfPresent([Node?].self, forKey: .nodes)?.compactMap(\.self) ?? []
        totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount)
    }
}

nonisolated struct NodeReply<Node: Decodable>: Decodable { var node: Node? }

nonisolated struct ViewerReply: Decodable { var viewer: Person }

nonisolated struct ProjectsReply: Decodable {
    struct Viewer: Decodable {
        var id: String
        var login: String
        var name: String?
        var avatarUrl: URL?
        var projectsV2: Nodes<Summary>?
        var organizations: Nodes<Organization>?
    }
    struct Organization: Decodable { var login: String; var projectsV2: Nodes<Summary>? }
    struct Summary: Decodable {
        var id: String
        var title: String
        var number: Int
        var closed: Bool

        func project(owner: String) -> ProjectSummary {
            ProjectSummary(id: id, title: title, owner: owner, number: number, isClosed: closed)
        }
    }

    var viewer: Viewer
    /// Only when asked for by name.
    var organization: Organization?

    var person: Person { Person(id: viewer.id, login: viewer.login, name: viewer.name, avatarUrl: viewer.avatarUrl) }

    /// Organizations first, since that's where shared work lives. Closed projects are left out.
    var projects: [ProjectSummary] {
        let shared = ((viewer.organizations?.nodes ?? []) + [organization].compactMap(\.self)).flatMap { owner in
            (owner.projectsV2?.nodes ?? []).map { $0.project(owner: owner.login) }
        }
        let own = (viewer.projectsV2?.nodes ?? []).map { $0.project(owner: viewer.login) }
        return (shared + own).filter { !$0.isClosed }
    }
}

nonisolated struct ProjectNode: Decodable {
    struct Owner: Decodable { var login: String? }
    struct Repository: Decodable { var nameWithOwner: String }
    struct Reference: Decodable { var id: String? }

    struct RawField: Decodable {
        struct IssueField: Decodable {
            struct Option: Decodable { var id: String; var name: String; var optionColor: String }
            var id: String?
            var options: [Option]?
        }
        struct Configuration: Decodable {
            var iterations: [RawIteration]
            var completedIterations: [RawIteration]
        }
        var id: String?
        var name: String?
        var dataType: String?
        var issueField: IssueField?
        var options: [FieldOption]?
        var configuration: Configuration?
    }
    struct RawIteration: Decodable { var id: String; var title: String; var startDate: String; var duration: Int }

    struct RawView: Decodable {
        struct Sort: Decodable { var direction: String; var field: Reference }
        var id: String
        var name: String
        var layout: String
        var filter: String?
        var groupByFields: Nodes<Reference>?
        var verticalGroupByFields: Nodes<Reference>?
        var sortByFields: Nodes<Sort>?
        var fields: Nodes<Reference>?
    }

    var id: String
    var title: String
    var number: Int
    var url: URL
    var viewerCanUpdate: Bool
    var owner: Owner
    var repositories: Nodes<Repository>
    var items: Nodes<Reference>
    var fields: Nodes<RawField>
    var views: Nodes<RawView>

    var project: Project {
        let fields = fields.nodes.compactMap(Self.field)
        return Project(
            id: id, title: title, owner: owner.login ?? "", number: number, url: url, canEdit: viewerCanUpdate,
            fields: fields, views: views.nodes.map { Self.view($0, fields: fields) },
            repositories: repositories.nodes.map(\.nameWithOwner)
        )
    }

    private static func field(_ raw: RawField) -> Field? {
        guard let id = raw.id, let name = raw.name else { return nil }
        let kind: Field.Kind
        switch raw.dataType {
        case "SINGLE_SELECT":
            // A field shared by the organization keeps its options with the organization.
            let shared = raw.issueField?.options?.map { FieldOption(id: $0.id, name: $0.name, color: $0.optionColor) }
            kind = .singleSelect(shared ?? raw.options ?? [])
        case "ITERATION":
            let all = (raw.configuration?.completedIterations ?? []) + (raw.configuration?.iterations ?? [])
            kind = .iteration(all.compactMap { raw in
                CalendarDay(raw.startDate).map { Iteration(id: raw.id, title: raw.title, start: $0, days: raw.duration) }
            }.sorted { $0.start < $1.start })
        case "TEXT": kind = .text
        case "NUMBER": kind = .number
        case "DATE": kind = .date
        case "TITLE": kind = .title
        case "ASSIGNEES": kind = .assignees
        case "LABELS": kind = .labels
        case "REPOSITORY": kind = .repository
        case "MILESTONE": kind = .milestone
        case "PARENT_ISSUE": kind = .parent
        case "SUB_ISSUES_PROGRESS": kind = .subIssues
        case "LINKED_PULL_REQUESTS": kind = .pullRequests
        case "ISSUE_TYPE": kind = .type
        case "CREATED": kind = .created
        case "UPDATED": kind = .updated
        case "CLOSED": kind = .closed
        default: kind = .unsupported
        }
        return Field(id: id, name: name, kind: kind, issueFieldID: raw.issueField?.id)
    }

    private static func view(_ raw: RawView, fields: [Field]) -> SavedView {
        let layout: SavedView.Layout = switch raw.layout {
        case "BOARD_LAYOUT": .board
        case "ROADMAP_LAYOUT": .roadmap
        default: .table
        }
        return SavedView(
            id: raw.id, name: raw.name, layout: layout, filter: raw.filter ?? "",
            columnFieldID: raw.verticalGroupByFields?.nodes.first?.id,
            groupFieldID: raw.groupByFields?.nodes.first?.id,
            sort: raw.sortByFields?.nodes.compactMap { sort in
                sort.field.id.map { SavedView.Sort(fieldID: $0, ascending: sort.direction == "ASC") }
            } ?? [],
            visibleFieldIDs: raw.fields?.nodes.compactMap(\.id) ?? []
        )
    }
}

nonisolated struct ItemsNode: Decodable {
    struct PageInfo: Decodable { var hasNextPage: Bool; var endCursor: String? }
    struct Items: Decodable {
        var totalCount: Int
        var pageInfo: PageInfo?
        var nodes: [ItemNode?]?
    }
    var items: Items
}

nonisolated struct ItemNode: Decodable {
    struct Reference: Decodable { var id: String? }
    struct IssueValue: Decodable { var number: Double?; var date: String?; var text: String?; var optionId: String? }
    struct PullRequest: Decodable { var number: Int; var url: URL; var state: String; var isDraft: Bool }
    struct LinkedPullRequests: Decodable { var pullRequests: Nodes<PullRequest>? }
    struct Value: Decodable {
        var field: Reference?
        var optionId: String?
        var iterationId: String?
        var number: Double?
        var date: String?
        var text: String?
        var issueFieldValue: IssueValue?

        var value: FieldValue? {
            if let id = optionId ?? issueFieldValue?.optionId { return .option(id) }
            if let iterationId { return .iteration(iterationId) }
            if let number = number ?? issueFieldValue?.number { return .number(number) }
            if let day = (date ?? issueFieldValue?.date).flatMap(CalendarDay.init) { return .date(day) }
            if let text = text ?? issueFieldValue?.text { return .text(text) }
            return nil
        }
    }

    struct Repository: Decodable { var nameWithOwner: String }
    struct Milestone: Decodable { var title: String }
    struct Summary: Decodable { var total: Int; var completed: Int }
    struct Count: Decodable { var totalCount: Int }
    struct Content: Decodable {
        var __typename: String
        var id: String?
        var number: Int?
        var title: String?
        var url: URL?
        var createdAt: Date?
        var updatedAt: Date?
        var closedAt: Date?
        var issueState: String?
        var stateReason: String?
        var pullRequestState: String?
        var issueType: IssueType?
        var repository: Repository?
        var milestone: Milestone?
        var parent: Card.Parent?
        var assignees: Nodes<Person>?
        var draftAssignees: Nodes<Person>?
        var labels: Nodes<CardLabel>?
        var subIssuesSummary: Summary?
        var comments: Count?
    }

    var id: String
    var fieldValues: Nodes<Value>
    var linkedPullRequests: LinkedPullRequests?
    var content: Content?

    func card(in project: Project) -> Card {
        let custom = Set(project.editableFields.map(\.id))
        var values: [String: FieldValue] = [:]
        for value in fieldValues.nodes {
            if let id = value.field?.id, custom.contains(id) { values[id] = value.value }
        }
        let kind: Card.Kind = switch content?.__typename {
        case "Issue": .issue
        case "PullRequest": .pullRequest
        case "DraftIssue": .draft
        default: .hidden
        }
        return Card(
            id: id,
            contentID: content?.id,
            kind: kind,
            number: content?.number,
            title: content?.title ?? "A card you don't have access to",
            state: Self.state(content),
            url: content?.url,
            type: content?.issueType,
            repository: content?.repository?.nameWithOwner,
            labels: content?.labels?.nodes ?? [],
            assignees: content?.assignees?.nodes ?? content?.draftAssignees?.nodes ?? [],
            milestone: content?.milestone?.title,
            parent: content?.parent,
            subIssues: content?.subIssuesSummary?.total ?? 0,
            subIssuesDone: content?.subIssuesSummary?.completed ?? 0,
            pullRequests: (linkedPullRequests?.pullRequests?.nodes ?? []).map {
                Card.PullRequest(number: $0.number, url: $0.url, state: Self.pullRequestState($0.state), isDraft: $0.isDraft)
            },
            commentCount: content?.comments?.totalCount ?? 0,
            created: content?.createdAt,
            updated: content?.updatedAt,
            closed: content?.closedAt,
            values: values
        )
    }

    private static func state(_ content: Content?) -> Card.State {
        if let state = content?.pullRequestState { return pullRequestState(state) }
        guard content?.issueState == "CLOSED" else { return .open }
        return content?.stateReason == "NOT_PLANNED" || content?.stateReason == "DUPLICATE" ? .notPlanned : .completed
    }

    private static func pullRequestState(_ state: String) -> Card.State {
        state == "OPEN" ? .open : state == "MERGED" ? .merged : .closed
    }
}

nonisolated struct DetailNode: Decodable {
    struct Author: Decodable {
        var login: String
        var avatarUrl: URL?
        var person: Person { Person(id: login, login: login, avatarUrl: avatarUrl) }
    }
    struct Comment: Decodable {
        var id: String
        var body: String
        var bodyHTML: String
        var createdAt: Date
        var viewerCanUpdate: Bool
        var author: Author?
    }
    struct SubIssue: Decodable { var id: String; var number: Int; var title: String; var state: String; var url: URL }

    var body: String?
    var bodyHTML: String?
    var viewerCanUpdate: Bool?
    var author: Author?
    var creator: Author?
    var subIssues: Nodes<SubIssue>?
    var comments: Nodes<Comment>?

    var detail: CardDetail {
        let comments = comments?.nodes ?? []
        return CardDetail(
            body: body ?? "",
            html: bodyHTML ?? "",
            author: (author ?? creator)?.person,
            canEdit: viewerCanUpdate ?? true,
            comments: comments.map {
                .init(id: $0.id, author: $0.author?.person, body: $0.body, html: $0.bodyHTML, created: $0.createdAt, canEdit: $0.viewerCanUpdate)
            },
            hiddenCommentCount: max(0, (self.comments?.totalCount ?? 0) - comments.count),
            subIssues: (subIssues?.nodes ?? []).map {
                .init(id: $0.id, number: $0.number, title: $0.title, isOpen: $0.state == "OPEN", url: $0.url)
            }
        )
    }
}

nonisolated struct RepositoryReply: Decodable {
    struct Repository: Decodable {
        var id: String
        var nameWithOwner: String
        var labels: Nodes<CardLabel>?
        var assignableUsers: Nodes<Person>?
        var issueTypes: Nodes<IssueType>?
    }
    var repository: Repository

    var info: RepositoryInfo {
        RepositoryInfo(
            id: repository.id, name: repository.nameWithOwner, labels: repository.labels?.nodes ?? [],
            people: repository.assignableUsers?.nodes ?? [], types: repository.issueTypes?.nodes ?? []
        )
    }
}

nonisolated struct MyRepositoriesReply: Decodable {
    struct Repository: Decodable { var nameWithOwner: String; var hasIssuesEnabled: Bool; var isArchived: Bool }
    struct Owner: Decodable { var repositories: Nodes<Repository> }
    var viewer: Owner?
    var organization: Owner?

    /// Where a new issue can go.
    var names: [String] {
        ((viewer ?? organization)?.repositories.nodes ?? []).filter { $0.hasIssuesEnabled && !$0.isArchived }.map(\.nameWithOwner)
    }
}

/// The id of whatever a mutation made, wherever it sits in the reply.
nonisolated struct CreatedReply: Decodable {
    var id: String?

    init(from decoder: any Decoder) throws {
        let reply = try decoder.singleValueContainer().decode([String: [String: Value]?].self)
        id = reply.values.compactMap(\.self).flatMap(\.values).compactMap(\.id).first
    }

    struct Value: Decodable {
        var id: String?
        private enum CodingKeys: CodingKey { case id }
        init(from decoder: any Decoder) throws {
            id = try? decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .id)
        }
    }
}
