import Foundation

/// A project in the list the user picks from.
nonisolated struct ProjectSummary: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var owner: String
    var number: Int
    var isClosed = false
}

/// A GitHub project: its fields and saved views, without its cards.
nonisolated struct Project: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var owner: String
    var number: Int
    var url: URL
    var canEdit: Bool
    var fields: [Field]
    var views: [SavedView]
    /// Names of the repositories connected to the project, as "owner/name".
    var repositories: [String] = []

    func field(_ id: String?) -> Field? { fields.first { $0.id == id } }

    func field(named name: String) -> Field? {
        let key = Field.key(name)
        return fields.first { Field.key($0.name) == key }
    }

    var statusField: Field? {
        field(named: "Status").flatMap { $0.options.isEmpty ? nil : $0 } ?? fields.first { !$0.options.isEmpty }
    }

    /// The field cards flag their urgency with.
    var priorityField: Field? { fields.first(where: \.isPriority) }

    var iterationField: Field? { fields.first { !$0.iterations.isEmpty } }

    /// The number field that column totals add up.
    var estimateField: Field? {
        let numbers = fields.filter { $0.kind == .number }
        return numbers.first { ["effort", "estimate", "points", "story-points"].contains(Field.key($0.name)) } ?? numbers.first
    }

    /// Where a card's bar begins and ends on the roadmap when it has no iteration.
    var roadmapDates: (start: Field?, end: Field?) {
        let dates = fields.filter { $0.kind == .date }
        let start = dates.first { $0.name.localizedCaseInsensitiveContains("start") }
        let end = dates.first { $0.name.localizedCaseInsensitiveContains("target") || $0.name.localizedCaseInsensitiveContains("due") }
            ?? dates.first { $0.name.localizedCaseInsensitiveContains("end") && $0.id != start?.id }
            ?? dates.first { $0.id != start?.id }
        return (start, end)
    }

    /// Fields the app can change on a card, in the project's own order.
    var editableFields: [Field] { fields.filter(\.isCustom) }
}

nonisolated struct Field: Codable, Equatable, Identifiable, Sendable {
    enum Kind: Codable, Equatable, Sendable {
        case text, number, date
        case singleSelect([FieldOption])
        case iteration([Iteration])
        // Read from the issue itself.
        case title, assignees, labels, repository, milestone, parent, subIssues, pullRequests, type, created, updated, closed
        case unsupported
    }

    var id: String
    var name: String
    var kind: Kind
    /// Set when the value lives on the issue, shared by a whole organization, instead of on the project.
    /// Those are read and saved through a different part of GitHub's API.
    var issueFieldID: String?

    var options: [FieldOption] {
        if case .singleSelect(let options) = kind { options } else { [] }
    }

    /// Oldest first, finished iterations included.
    var iterations: [Iteration] {
        if case .iteration(let iterations) = kind { iterations } else { [] }
    }

    /// Its choices show as a flag wherever they appear.
    var isPriority: Bool { Field.key(name) == "priority" && !options.isEmpty }

    /// Made by the project's owner, as opposed to built into every issue.
    var isCustom: Bool {
        switch kind {
        case .text, .number, .date, .singleSelect, .iteration: true
        default: false
        }
    }

    /// Whether cards can be sorted into columns or sections by this field.
    var canGroup: Bool {
        switch kind {
        case .singleSelect, .iteration, .assignees, .labels, .repository, .milestone, .parent, .type: true
        default: false
        }
    }

    /// The way a field is written in a filter: "Start date" becomes "start-date".
    static func key(_ name: String) -> String {
        name.lowercased().replacing(" ", with: "-")
    }
}

nonisolated struct FieldOption: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    /// GitHub's color name, such as "GREEN".
    var color: String
}

nonisolated struct Iteration: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var start: CalendarDay
    var days: Int

    /// The first day after the iteration.
    var end: CalendarDay { start.adding(days: days) }
    var lastDay: CalendarDay { start.adding(days: days - 1) }

    func contains(_ day: CalendarDay) -> Bool { start <= day && day < end }
}

nonisolated extension [Iteration] {
    func current(on day: CalendarDay) -> Iteration? { last { $0.contains(day) } }
    func next(after day: CalendarDay) -> Iteration? { first { $0.start > day } }
    func previous(before day: CalendarDay) -> Iteration? { last { $0.end <= day } }
}

nonisolated struct SavedView: Codable, Equatable, Identifiable, Sendable {
    enum Layout: String, Codable, CaseIterable, Sendable {
        case board, table, roadmap
        /// The app's own. GitHub has no such layout, so only a built-in view uses it.
        case insights

        /// The layouts a view can switch between and be saved with.
        static let allCases: [Layout] = [.board, .table, .roadmap]
    }

    struct Sort: Codable, Equatable, Sendable {
        var fieldID: String
        var ascending = true
    }

    var id: String
    var name: String
    var layout: Layout
    /// Written in GitHub's filter language.
    var filter = ""
    var columnFieldID: String?
    var groupFieldID: String?
    var sort: [Sort] = []
    var visibleFieldIDs: [String] = []
    /// Built-in views come with the app. The rest live on GitHub.
    var isBuiltIn = false
}

nonisolated extension Project {
    /// Views every project gets, whatever has been saved on GitHub.
    var builtInViews: [SavedView] {
        let status = statusField?.id
        var views = [
            SavedView(id: "builtin.board", name: "Board", layout: .board, columnFieldID: status, isBuiltIn: true),
        ]
        if let iteration = iterationField {
            views.append(SavedView(id: "builtin.sprints", name: "Sprints", layout: .board, columnFieldID: iteration.id, isBuiltIn: true))
        }
        let parent = fields.first { $0.kind == .parent }?.id
        views.append(SavedView(id: "builtin.roadmap", name: "Roadmap", layout: .roadmap, filter: "is:open", groupFieldID: parent ?? status, isBuiltIn: true))
        // Last, so the keys for the views before it stay as they were.
        if iterationField != nil {
            views.append(SavedView(id: "builtin.insights", name: "Insights", layout: .insights, isBuiltIn: true))
        }
        return views
    }

    var allViews: [SavedView] { builtInViews + views }
}
