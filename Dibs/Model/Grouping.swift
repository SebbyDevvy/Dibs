import Foundation

/// Cards that share a value: a board column, a table section or a roadmap row group.
nonisolated struct CardGroup: Identifiable, Equatable, Sendable {
    /// What a card takes on when it moves into the group.
    enum Value: Equatable, Sendable {
        case field(FieldValue?)
        case assignee(Person?)
        case type(IssueType?)
        /// Labels, repositories, milestones and parents can't be set by moving a card.
        case fixed
    }

    var id: String
    var title: String
    var color: String?
    var iteration: Iteration?
    var value: Value
    var cards: [Card]

    static let none = "none"
}

nonisolated enum Grouping {
    /// Sorts cards into groups. Options and iterations keep the project's order, and empty ones stay
    /// when `keepsEmpty` is set, so a board still offers somewhere to drop a card.
    static func groups(_ cards: [Card], by field: Field?, today: CalendarDay, keepsEmpty: Bool) -> [CardGroup] {
        guard let field else { return [CardGroup(id: "all", title: "All", value: .fixed, cards: cards)] }

        switch field.kind {
        case .singleSelect(let options):
            let sorted = Dictionary(grouping: cards) { $0.option(in: field)?.id }
            let groups = options.map {
                CardGroup(id: $0.id, title: $0.name, color: $0.color, value: .field(.option($0.id)), cards: sorted[$0.id] ?? [])
            }
            return finish(groups, leftover: sorted[nil] ?? [], title: "No \(field.name.lowercased())", value: .field(nil), keepsEmpty: keepsEmpty)

        case .iteration(let iterations):
            let sorted = Dictionary(grouping: cards) { $0.iteration(in: field)?.id }
            let groups = iterations.compactMap { iteration -> CardGroup? in
                let cards = sorted[iteration.id] ?? []
                // A board shows where work can still go. Finished iterations appear only with open cards in them.
                if keepsEmpty, iteration.end <= today, !cards.contains(where: \.isOpen) { return nil }
                return CardGroup(id: iteration.id, title: iteration.title, iteration: iteration, value: .field(.iteration(iteration.id)), cards: cards)
            }
            // Closed cards that never had an iteration are history, not work to plan.
            let unplanned = (sorted[nil] ?? []).filter { !keepsEmpty || $0.isOpen }
            return finish(groups, leftover: unplanned, title: "No \(field.name.lowercased())", value: .field(nil), keepsEmpty: keepsEmpty)

        case .assignees:
            let people = Set(cards.flatMap(\.assignees)).sorted { $0.login.localizedStandardCompare($1.login) == .orderedAscending }
            let groups = people.map { person in
                CardGroup(id: person.id, title: person.login, value: .assignee(person), cards: cards.filter { $0.assignees.contains(person) })
            }
            return finish(groups, leftover: cards.filter(\.assignees.isEmpty), title: "Unassigned", value: .assignee(nil), keepsEmpty: false)

        case .type:
            return named(cards, none: "No type", key: { $0.type?.name }) { card in (card.type?.color, .type(card.type)) }
        case .labels:
            let labels = Set(cards.flatMap(\.labels)).sorted { $0.name < $1.name }
            // The same label has a different id in each repository.
            var seen: Set<String> = []
            let groups = labels.filter { seen.insert($0.name).inserted }.map { label in
                CardGroup(id: label.name, title: label.name, color: label.color, value: .fixed, cards: cards.filter { $0.labels.contains { $0.name == label.name } })
            }
            return finish(groups, leftover: cards.filter(\.labels.isEmpty), title: "No label", value: .fixed, keepsEmpty: false)
        case .repository:
            return named(cards, none: "Drafts", key: \.shortRepository) { _ in (nil, .fixed) }
        case .milestone:
            return named(cards, none: "No milestone", key: \.milestone) { _ in (nil, .fixed) }
        case .parent:
            return parents(cards)
        default:
            return [CardGroup(id: "all", title: "All", value: .fixed, cards: cards)]
        }
    }

    private static func parents(_ cards: [Card]) -> [CardGroup] {
        let sorted = Dictionary(grouping: cards) { $0.parent?.id }
        // In the order their first card appears, which follows the project's own order.
        var order: [Card.Parent] = []
        var seen: Set<String> = []
        for parent in cards.compactMap(\.parent) where seen.insert(parent.id).inserted { order.append(parent) }
        let groups = order.map { CardGroup(id: $0.id, title: $0.title, value: .fixed, cards: sorted[$0.id] ?? []) }
        return finish(groups, leftover: sorted[nil] ?? [], title: "No parent", value: .fixed, keepsEmpty: false)
    }

    private static func named(
        _ cards: [Card], none: String, key: (Card) -> String?, details: (Card) -> (String?, CardGroup.Value)
    ) -> [CardGroup] {
        let sorted = Dictionary(grouping: cards, by: key)
        let groups = sorted.keys.compactMap(\.self).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name in
            let cards = sorted[name] ?? []
            let (color, value) = cards.first.map(details) ?? (nil, .fixed)
            return CardGroup(id: name, title: name, color: color, value: value, cards: cards)
        }
        return finish(groups, leftover: sorted[nil] ?? [], title: none, value: .fixed, keepsEmpty: false)
    }

    private static func finish(
        _ groups: [CardGroup], leftover: [Card], title: String, value: CardGroup.Value, keepsEmpty: Bool
    ) -> [CardGroup] {
        let shown = keepsEmpty ? groups : groups.filter { !$0.cards.isEmpty }
        guard !leftover.isEmpty else { return shown }
        let none = CardGroup(id: CardGroup.none, title: title, value: value, cards: leftover)
        return keepsEmpty ? [none] + shown : shown + [none]
    }

    /// Sorts by each rule in turn. Cards without a value go last either way.
    static func sort(_ cards: [Card], by rules: [SavedView.Sort], in project: Project) -> [Card] {
        let rules = rules.compactMap { rule in project.field(rule.fieldID).map { ($0, rule.ascending) } }
        guard !rules.isEmpty else { return cards }
        return cards.enumerated().sorted { a, b in
            for (field, ascending) in rules {
                switch (key(a.element, field), key(b.element, field)) {
                case (nil, nil): continue
                case (nil, _): return false
                case (_, nil): return true
                case (let x?, let y?):
                    if x == y { continue }
                    return ascending ? x < y : y < x
                }
            }
            return a.offset < b.offset
        }.map(\.element)
    }

    private enum Key: Comparable {
        case number(Double)
        case text(String)

        static func < (a: Key, b: Key) -> Bool {
            switch (a, b) {
            case (.number(let x), .number(let y)): x < y
            case (.text(let x), .text(let y)): x.localizedStandardCompare(y) == .orderedAscending
            case (.number, .text): true
            case (.text, .number): false
            }
        }
    }

    private static func key(_ card: Card, _ field: Field) -> Key? {
        switch field.kind {
        case .number: card.number(in: field).map(Key.number)
        case .date: card.date(in: field).map { .number($0.utcDate.timeIntervalSince1970) }
        case .singleSelect(let options): card.option(in: field).flatMap { options.firstIndex(of: $0) }.map { .number(Double($0)) }
        case .iteration: card.iteration(in: field).map { .number($0.start.utcDate.timeIntervalSince1970) }
        case .text: if case .text(let text) = card.values[field.id] { .text(text) } else { nil }
        case .title: .text(card.title)
        case .assignees: card.assignees.first.map { .text($0.login) }
        case .labels: card.labels.first.map { .text($0.name) }
        case .repository: card.repository.map(Key.text)
        case .milestone: card.milestone.map(Key.text)
        case .parent: card.parent.map { .text($0.title) }
        case .type: card.type.map { .text($0.name) }
        case .subIssues: card.subIssues > 0 ? .number(Double(card.subIssuesDone) / Double(card.subIssues)) : nil
        case .pullRequests: card.pullRequests.first.map { .number(Double($0.number)) }
        case .created: card.created.map { .number($0.timeIntervalSince1970) }
        case .updated: card.updated.map { .number($0.timeIntervalSince1970) }
        case .closed: card.closed.map { .number($0.timeIntervalSince1970) }
        case .unsupported: nil
        }
    }
}
