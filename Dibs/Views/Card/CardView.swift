import SwiftUI

/// A card on the board. The title leads. Under it come the values its view shows, then what identifies the card.
struct CardView: View {
    var card: Card
    var face: CardFace
    var isOpen = false
    /// The arrow keys are on it.
    var hasCursor = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(card.title).font(.body.weight(.medium)).lineLimit(4).frame(maxWidth: .infinity, alignment: .leading)

            if face.showsParent, let parent = card.parent {
                Label(parent.title, systemImage: "arrow.turn.left.up")
                    .font(.small).foregroundStyle(.secondary).lineLimit(1)
                    .accessibilityLabel("Part of \(parent.title)")
            }
            if hasValues { FlowLayout(spacing: 10, lineSpacing: 5) { values }.font(.small) }
            footer
        }
        .padding(Space.card)
        .background(.accent(hasCursor ? .soft : nil), in: .rect(cornerRadius: Radius.card))
        .background(Color.surface, in: .rect(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(isOpen || hasCursor ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator.opacity(0.7)), lineWidth: isOpen || hasCursor ? Accent.outline : 1)
        }
        .contentShape(.rect(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: Values

    private var priority: FieldOption? { card.option(in: face.priority) }
    private var type: IssueType? { face.showsType ? card.type : nil }
    private var iteration: Iteration? { card.iteration(in: face.iteration) }
    private var labels: [CardLabel] { face.showsLabels ? card.labels : [] }
    private var options: [FieldOption] { face.options.compactMap { card.option(in: $0) } }

    private var hasValues: Bool { priority != nil || type != nil || iteration != nil || !labels.isEmpty || !options.isEmpty }

    /// Plain words, so the labels are the only capsules and the flag is the only shape that isn't a dot.
    @ViewBuilder private var values: some View {
        ForEach(options) { OptionTag(name: $0.name, color: $0.color) }
        if let priority {
            OptionTag(name: priority.name, color: priority.color, isFlag: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(face.priority?.name ?? "Priority") \(priority.name)")
        }
        if let type { OptionTag(name: type.name, color: type.color) }
        if let iteration {
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.2.circlepath").imageScale(.small).foregroundStyle(.secondary)
                Text(iteration.title).lineLimit(1)
            }
        }
        ForEach(labels.prefix(4)) { LabelTag(label: $0) }
        if labels.count > 4 { Text("+\(labels.count - 4)").foregroundStyle(.secondary) }
    }

    // MARK: Footer

    /// An open issue is what a card is expected to be, so only the others say what they are.
    private var showsState: Bool { card.kind != .issue || card.state != .open }

    private var reference: String {
        guard let number = card.number else { return card.stateName }
        return face.showsRepository ? card.reference : "#\(number)"
    }

    private var estimate: Double? { card.number(in: face.estimate) }

    private var footer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                if showsState { Image(systemName: card.icon).foregroundStyle(card.iconColor).accessibilityLabel(card.stateName) }
                Text(reference).lineLimit(1).truncationMode(.head)
            }
            if face.showsSubIssues, card.subIssues > 0 {
                Label("\(card.subIssuesDone)/\(card.subIssues)", systemImage: "checklist")
                    .accessibilityLabel("\(card.subIssuesDone) of \(card.subIssues) sub-issues done")
                    .fixedSize()
            }
            if face.showsPullRequests, !card.pullRequests.isEmpty {
                Image(systemName: "arrow.triangle.pull").accessibilityLabel("Has a pull request")
            }
            if card.commentCount > 0 {
                Label("\(card.commentCount)", systemImage: "bubble").accessibilityLabel("\(card.commentCount) comments").fixedSize()
            }
            Spacer(minLength: 0)
            if let estimate {
                Text(estimate.short).fontWeight(.semibold).foregroundStyle(.primary)
                    .padding(.horizontal, 8).padding(.vertical, 2).background(.quaternary, in: .capsule)
                    .accessibilityLabel("\(face.estimate?.name ?? "Estimate") \(estimate.short)")
            }
            if face.showsAssignees, !card.assignees.isEmpty {
                // Each has a rim in the card's color, so the ones that overlap stay apart.
                HStack(spacing: -5) {
                    ForEach(card.assignees.prefix(3)) { Avatar(person: $0, size: 18).padding(1).background(Color.surface, in: .circle) }
                }
            }
        }
        // As tall as the people in it, so a card with nobody on it keeps the same rhythm.
        .frame(minHeight: 20)
        .font(.small)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .labelStyle(TightLabelStyle())
    }
}

struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.tight) { configuration.icon; configuration.title }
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
