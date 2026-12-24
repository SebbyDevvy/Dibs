import SwiftUI

/// A card on the board.
struct CardView: View {
    var card: Card
    var project: Project
    /// The field the columns show, which would only repeat the column's name.
    var hiddenFieldID: String?
    var isOpen = false
    /// The arrow keys are on it.
    var hasCursor = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: card.icon).foregroundStyle(card.iconColor).accessibilityLabel(card.stateName)
                Text(card.reference.isEmpty ? "Draft" : card.reference).lineLimit(1)
                Spacer(minLength: 4)
                ForEach(card.assignees.prefix(3)) { Avatar(person: $0) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Text(card.title).font(.callout.weight(.medium)).lineLimit(4).frame(maxWidth: .infinity, alignment: .leading)

            if let parent = card.parent {
                Label(parent.title, systemImage: "arrow.turn.left.up")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .accessibilityLabel("Part of \(parent.title)")
            }
            if !tags.isEmpty || !card.labels.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(tags, id: \.name) { tag in
                        OptionTag(name: tag.name, color: tag.color)
                            .font(.caption).padding(.horizontal, 7).padding(.vertical, 2).background(.quaternary.opacity(0.6), in: .capsule)
                    }
                    ForEach(card.labels.prefix(4)) { LabelTag(label: $0) }
                    if card.labels.count > 4 { Text("+\(card.labels.count - 4)").font(.caption).foregroundStyle(.secondary) }
                }
            }
            if hasFooter { footer }
        }
        .padding(12)
        .background(.tint.opacity(hasCursor ? 0.12 : 0), in: .rect(cornerRadius: 14))
        .background(Color.surface, in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isOpen || hasCursor ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator.opacity(0.7)), lineWidth: isOpen || hasCursor ? 2 : 1)
        }
        .contentShape(.rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
    }

    /// The type and any choices made in the project's own fields.
    private var tags: [(name: String, color: String?)] {
        let type = card.type.map { [($0.name, $0.color)] } ?? []
        let status = project.statusField?.id
        let options = project.fields.filter { $0.id != hiddenFieldID && $0.id != status }.compactMap { card.option(in: $0) }
        return type + options.map { ($0.name, $0.color) }
    }

    private var iteration: Iteration? {
        let field = project.iterationField
        return field?.id == hiddenFieldID ? nil : card.iteration(in: field)
    }

    private var estimate: Double? { card.number(in: project.estimateField) }

    private var hasFooter: Bool {
        iteration != nil || estimate != nil || card.subIssues > 0 || card.commentCount > 0 || !card.pullRequests.isEmpty
    }

    private var footer: some View {
        HStack(spacing: 11) {
            if let iteration { Label(iteration.title, systemImage: "arrow.triangle.2.circlepath").lineLimit(1) }
            if card.subIssues > 0 {
                Label("\(card.subIssuesDone)/\(card.subIssues)", systemImage: "checklist")
                    .accessibilityLabel("\(card.subIssuesDone) of \(card.subIssues) sub-issues done")
            }
            if !card.pullRequests.isEmpty {
                Image(systemName: "arrow.triangle.pull").accessibilityLabel("Has a pull request")
            }
            if card.commentCount > 0 {
                Label("\(card.commentCount)", systemImage: "bubble").accessibilityLabel("\(card.commentCount) comments")
            }
            Spacer(minLength: 0)
            if let estimate {
                Text(estimate.short).fontWeight(.semibold).foregroundStyle(.primary)
                    .padding(.horizontal, 8).padding(.vertical, 1).background(.quaternary, in: .capsule)
                    .accessibilityLabel("\(project.estimateField?.name ?? "Estimate") \(estimate.short)")
            }
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .labelStyle(TightLabelStyle())
    }
}

struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
    }
}

/// What a right-click or long press on a card offers, in every layout.
struct CardMenu: View {
    var store: BoardStore
    var project: Project
    var card: Card
    @Environment(\.openURL) private var openURL

    var body: some View {
        if project.canEdit {
            ForEach([project.statusField, project.iterationField].compactMap(\.self).filter(card.canEdit)) { field in
                Menu(field.name) { FieldChoices(store: store, card: card, field: field) }
            }
            if card.kind == .issue {
                if card.isOpen {
                    Button("Close as Done", systemImage: "checkmark.circle") { store.apply(.state(.completed), to: card.id) }
                } else {
                    Button("Reopen", systemImage: "arrow.uturn.backward.circle") { store.apply(.state(.open), to: card.id) }
                }
            }
            Divider()
        }
        if let url = card.url {
            // The app answers links to its own cards, so ask for the browser directly.
            Button("Open on GitHub", systemImage: "arrow.up.right.square") { openURL.external(url) }
            Button("Copy Link", systemImage: "link") { Clipboard.copy(url.absoluteString) }
        }
    }
}

/// The options of a single-select or iteration field, as menu items.
struct FieldChoices: View {
    var store: BoardStore
    var card: Card
    var field: Field

    var body: some View {
        switch field.kind {
        case .singleSelect(let options):
            ForEach(options) { option in item(option.name, .option(option.id)) }
        case .iteration(let iterations):
            let today = store.today
            ForEach(iterations.filter { $0.end > today }) { iteration in
                item(iteration.contains(today) ? "\(iteration.title) (current)" : iteration.title, .iteration(iteration.id))
            }
            Menu("Finished") {
                ForEach(iterations.filter { $0.end <= today }.reversed()) { item($0.title, .iteration($0.id)) }
            }
        default: EmptyView()
        }
        if card.values[field.id] != nil {
            Divider()
            Button("Clear") { store.apply(.field(field.id, nil), to: card.id) }
        }
    }

    private func item(_ title: String, _ value: FieldValue) -> some View {
        Button { store.apply(.field(field.id, value), to: card.id) } label: {
            if card.values[field.id] == value { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}

extension OpenURLAction {
    /// Opens the browser even for addresses the app would normally handle itself.
    @MainActor func external(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }
}
