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

    /// Whether the card still has what this edit gave it. GitHub may list labels and people in another order.
    func isShown(on card: Card) -> Bool {
        switch self {
        case .labels(let labels): Set(labels.map(\.id)) == Set(card.labels.map(\.id))
        case .assignees(let people): Set(people.map(\.id)) == Set(card.assignees.map(\.id))
        case .type(let type): type?.id == card.type?.id
        case .field, .title, .state: reversed(on: card) == self
        }
    }

    /// What the Undo menu calls the changed part.
    func name(in project: Project) -> String {
        if case .field(let id, _) = self { return project.field(id)?.name ?? "Field" }
        return part.capitalized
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
    /// What an earlier try already made, so trying again goes on from there instead of making a second one.
    var made: Made?

    enum Made: Equatable, Sendable {
        /// The id of an issue that isn't known to be on the project yet.
        case issue(String)
        /// The id of a card on the project.
        case card(String)
    }
}

/// A new task that is on the project.
nonisolated struct CreatedCard: Sendable {
    var card: Card
    /// Names of the fields that couldn't be saved, and why.
    var unsavedFields: [String] = []
    var problem: (any Error)?
}

/// Part of a new task was made before something went wrong. Put `made` in the `NewCard` to finish it.
nonisolated struct UnfinishedCard: LocalizedError {
    var made: NewCard.Made
    var reason: any Error

    var errorDescription: String? {
        let start = switch made {
        case .issue: "The issue is on GitHub, but couldn't be added to this project."
        case .card: "The task was made, but couldn't be loaded."
        }
        return "\(start) \(reason.localizedDescription)"
    }
}
