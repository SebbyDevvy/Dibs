import Foundation

/// One change to one part of a card.
nonisolated enum Edit: Equatable, Sendable {
    case field(String, FieldValue?)
    case title(String)
    case state(Card.State)
    case labels([CardLabel])
    case assignees([Person])
    case type(IssueType?)

    /// Names the part being changed, so a newer change to it wins over an older one.
    var part: String {
        switch self {
        case .field(let id, _): id
        case .title: "title"
        case .state: "state"
        case .labels: "labels"
        case .assignees: "assignees"
        case .type: "type"
        }
    }

    func apply(to card: inout Card) {
        switch self {
        case .field(let id, let value): card.values[id] = value
        case .title(let title): card.title = title
        case .state(let state): card.state = state
        case .labels(let labels): card.labels = labels
        case .assignees(let people): card.assignees = people
        case .type(let type): card.type = type
        }
    }

    /// The edit that would put the card back the way it is now.
    func reversed(on card: Card) -> Edit {
        switch self {
        case .field(let id, _): .field(id, card.values[id])
        case .title: .title(card.title)
        case .state: .state(card.state)
        case .labels: .labels(card.labels)
        case .assignees: .assignees(card.assignees)
        case .type: .type(card.type)
        }
    }

    func isAllowed(on card: Card, in project: Project) -> Bool {
        guard project.canEdit else { return false }
        switch self {
        case .field(let id, _): return project.field(id).map(card.canEdit) ?? false
        case .title(let title): return card.canEditContent && !title.trimmingCharacters(in: .whitespaces).isEmpty
        case .assignees: return card.canEditContent
        case .state, .labels, .type: return card.kind == .issue
        }
    }
}

/// A new task before it exists on GitHub.
nonisolated struct NewCard: Equatable, Sendable {
    var title = ""
    var body = ""
    /// Without a repository the card becomes a draft that lives only on the project.
    var repository: RepositoryInfo?
    var type: IssueType?
    var labels: [CardLabel] = []
    var assignees: [Person] = []
    var parentID: String?
    var values: [String: FieldValue] = [:]
}
