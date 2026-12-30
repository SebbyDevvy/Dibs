import Foundation

/// The choices made in the filter bar, added on top of a view's own filter.
nonisolated struct Facets: Equatable, Sendable {
    struct Choice: Hashable, Identifiable, Sendable {
        /// What goes in the filter, such as `Backlog` or `@current`.
        var value: String
        var title: String
        /// GitHub's color name or a hex value.
        var color: String?
        var id: String { value }
    }

    struct Facet: Identifiable, Sendable {
        /// The filter word, such as `status` or `label`.
        var key: String
        var title: String
        var icon: String
        var choices: [Choice]
        var id: String { key }
    }

    /// Stands for "has no value".
    static let none = "\u{0}none"

    var selected: [String: Set<String>] = [:]

    var isEmpty: Bool { selected.values.allSatisfy(\.isEmpty) }
    var count: Int { selected.values.count { !$0.isEmpty } }

    /// The same choices written in GitHub's filter language.
    var filter: String {
        selected.keys.sorted().compactMap { key -> String? in
            guard let values = selected[key], !values.isEmpty else { return nil }
            let named = values.subtracting([Self.none]).sorted().map(FilterQuery.quoted).joined(separator: ",")
            let has = named.isEmpty ? nil : "\(key):\(named)"
            guard values.contains(Self.none) else { return has }
            return has.map { "(\($0) or no:\(key))" } ?? "no:\(key)"
        }.joined(separator: " ")
    }

    /// Everything worth filtering by in this project, given the cards it holds.
    static func available(in project: Project, cards: [Card], viewer: String?) -> [Facet] {
        var facets: [Facet] = []
        for field in project.fields where field.isCustom {
            switch field.kind {
            case .singleSelect(let options):
                let choices = options.map { Choice(value: $0.name, title: $0.name, color: $0.color) }
                facets.append(Facet(key: Field.key(field.name), title: field.name, icon: field.isPriority ? "flag" : "circle.lefthalf.filled", choices: choices))
            case .iteration(let iterations):
                let choices = [Choice(value: "@current", title: "Current"), Choice(value: "@next", title: "Next"), Choice(value: "@previous", title: "Previous")]
                    + iterations.reversed().map { Choice(value: $0.title, title: $0.title) }
                facets.append(Facet(key: Field.key(field.name), title: field.name, icon: "arrow.triangle.2.circlepath", choices: choices))
            default: break
            }
        }

        let logins = Set(cards.flatMap { $0.assignees.map(\.login) }).sorted()
        let me = viewer.map { login in logins.contains(login) ? [Choice(value: "@me", title: "Me")] : [] } ?? []
        add("assignee", "Assignee", "person", me + logins.map { Choice(value: $0, title: $0) })

        var colors: [String: String] = [:]
        for label in cards.flatMap(\.labels) { colors[label.name] = label.color }
        add("label", "Label", "tag", colors.keys.sorted().map { Choice(value: $0, title: $0, color: colors[$0]) })

        add("type", "Type", "square.on.circle", Set(cards.compactMap(\.type)).sorted { $0.name < $1.name }
            .map { Choice(value: $0.name, title: $0.name, color: $0.color) })

        let repositories = Set(cards.compactMap(\.repository)).sorted()
        if repositories.count > 1 {
            add("repo", "Repository", "folder", repositories.map { Choice(value: $0, title: $0.split(separator: "/").last.map(String.init) ?? $0) })
        }
        add("milestone", "Milestone", "signpost.right", Set(cards.compactMap(\.milestone)).sorted().map { Choice(value: $0, title: $0) })
        facets.append(Facet(key: "is", title: "State", icon: "circle.dashed", choices: [
            Choice(value: "open", title: "Open"), Choice(value: "closed", title: "Closed"), Choice(value: "issue", title: "Issues"),
            Choice(value: "pr", title: "Pull requests"), Choice(value: "draft", title: "Drafts"),
        ]))
        return facets

        func add(_ key: String, _ title: String, _ icon: String, _ choices: [Choice]) {
            if !choices.isEmpty { facets.append(Facet(key: key, title: title, icon: icon, choices: choices)) }
        }
    }
}
