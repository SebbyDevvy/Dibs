import Foundation

nonisolated struct Person: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var login: String
    var name: String?
    var avatarUrl: URL?
}

nonisolated struct CardLabel: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    /// Hex without the "#".
    var color: String
}

nonisolated struct IssueType: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var color: String?
}

nonisolated enum FieldValue: Codable, Hashable, Sendable {
    case text(String)
    case number(Double)
    case date(CalendarDay)
    /// The id of a single-select option.
    case option(String)
    /// The id of an iteration.
    case iteration(String)
}

nonisolated struct Card: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case issue, pullRequest, draft, hidden }
    enum State: String, Codable, Sendable { case open, completed, notPlanned, merged, closed }

    struct Parent: Codable, Hashable, Sendable {
        var id: String
        var number: Int
        var title: String
    }

    struct PullRequest: Codable, Hashable, Sendable {
        var number: Int
        var url: URL
        var state: State
        var isDraft: Bool
    }

    /// The id of the card on the project.
    var id: String
    /// The id of the issue, pull request or draft itself.
    var contentID: String?
    var kind: Kind
    var number: Int?
    var title: String
    var state: State = .open
    var url: URL?
    var type: IssueType?
    /// "owner/name"
    var repository: String?
    var labels: [CardLabel] = []
    var assignees: [Person] = []
    var milestone: String?
    var parent: Parent?
    var subIssues = 0
    var subIssuesDone = 0
    var pullRequests: [PullRequest] = []
    var commentCount = 0
    var created: Date?
    var updated: Date?
    var closed: Date?
    /// Values of the project's own fields, by field id.
    var values: [String: FieldValue] = [:]

    var isOpen: Bool { state == .open }
    /// Drafts and issues can be rewritten here. Pull requests belong to their code.
    var canEditContent: Bool { kind == .issue || kind == .draft }

    var shortRepository: String? { repository?.split(separator: "/").last.map(String.init) }

    /// How messages name the card.
    var shortName: String { number.map { "#\($0)" } ?? "the card" }

    var reference: String {
        [shortRepository, number.map { "#\($0)" }].compactMap(\.self).joined(separator: " ")
    }

    func option(in field: Field?) -> FieldOption? {
        guard let field, case .option(let id) = values[field.id] else { return nil }
        return field.options.first { $0.id == id }
    }

    func iteration(in field: Field?) -> Iteration? {
        guard let field, case .iteration(let id) = values[field.id] else { return nil }
        return field.iterations.first { $0.id == id }
    }

    func number(in field: Field?) -> Double? {
        guard let field, case .number(let value) = values[field.id] else { return nil }
        return value
    }

    func date(in field: Field?) -> CalendarDay? {
        guard let field, case .date(let value) = values[field.id] else { return nil }
        return value
    }

    /// Values on the issue itself need an issue to live on, so drafts can't have them.
    func canEdit(_ field: Field) -> Bool {
        guard field.isCustom, kind != .hidden else { return false }
        return field.issueFieldID == nil || kind == .issue
    }
}

/// What loads when a card is opened.
nonisolated struct CardDetail: Equatable, Sendable {
    struct Comment: Equatable, Identifiable, Sendable {
        var id: String
        var author: Person?
        var body: String
        var html: String
        var created: Date
        var canEdit: Bool
    }

    struct SubIssue: Equatable, Identifiable, Sendable {
        var id: String
        var number: Int
        var title: String
        var isOpen: Bool
        var url: URL
    }

    var body: String
    /// GitHub's own rendering. Only used to find working addresses for private images.
    var html: String
    var author: Person?
    var canEdit: Bool
    var comments: [Comment]
    var hiddenCommentCount = 0
    var subIssues: [SubIssue]
}

/// What a repository offers when editing its issues.
nonisolated struct RepositoryInfo: Equatable, Sendable {
    var id: String
    var name: String
    var labels: [CardLabel]
    var people: [Person]
    var types: [IssueType]
}

/// A project and its cards at one moment, saved so the app opens with something to show.
nonisolated struct Snapshot: Codable, Equatable, Sendable {
    var project: Project
    var cards: [Card]
    var loadedAt: Date
}
