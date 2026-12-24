import Foundation

/// What a card on the board shows besides its title: the fields its view chose, or a sensible few.
nonisolated struct CardFace: Equatable, Sendable {
    /// Single-select fields, each shown as a dot and a name.
    var options: [Field] = []
    /// Shown as a flag, so what's urgent stands out from the other values.
    var priority: Field?
    var iteration: Field?
    var estimate: Field?
    var showsType = true
    var showsLabels = true
    var showsAssignees = true
    var showsParent = true
    var showsSubIssues = true
    var showsPullRequests = true
    /// The repository's name is only worth its room when the cards come from several.
    var showsRepository = false

    /// - Parameter columns: The field the board's columns show, which a card would only repeat.
    init(project: Project, view: SavedView, columns: Field?, cards: [Card]) {
        // A view saved on GitHub lists its fields. The app's own views list none.
        let chosen = Set(view.visibleFieldIDs)
        func shows(_ field: Field?) -> Bool {
            guard let field, field.id != columns?.id else { return false }
            return chosen.isEmpty || chosen.contains(field.id)
        }
        func shows(_ kind: Field.Kind) -> Bool {
            // Every project has these fields. Should one be missing, there's nothing to go by.
            guard let field = project.fields.first(where: { $0.kind == kind }) else { return true }
            return shows(field)
        }

        let priority = project.priorityField
        let status = project.statusField
        self.priority = shows(priority) ? priority : nil
        options = project.fields.filter { field in
            guard !field.options.isEmpty, field.id != priority?.id, shows(field) else { return false }
            // Left to itself a card shows its status, and no other field of this kind.
            return !chosen.isEmpty || field.id == status?.id
        }
        iteration = project.iterationField.flatMap { shows($0) ? $0 : nil }
        estimate = project.estimateField.flatMap { shows($0) ? $0 : nil }
        showsType = shows(.type)
        showsLabels = shows(.labels)
        showsAssignees = shows(.assignees)
        showsParent = shows(.parent)
        showsSubIssues = shows(.subIssues)
        showsPullRequests = shows(.pullRequests)
        showsRepository = Set(cards.compactMap(\.repository)).count > 1
    }
}
