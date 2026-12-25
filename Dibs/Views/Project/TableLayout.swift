import SwiftUI

struct TableLayout: View {
    var store: BoardStore
    var project: Project
    var cards: [Card]
    var focus: FocusState<ProjectFocus?>.Binding

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var collapsed: Set<String> = []

    /// The view's own columns, or a sensible few.
    private var fields: [Field] {
        let chosen = store.view.visibleFieldIDs.compactMap(project.field)
        let fields = chosen.isEmpty
            ? [project.statusField, project.iterationField, project.estimateField].compactMap(\.self) + project.fields.filter { $0.kind == .assignees }
            : chosen
        return fields.filter { $0.kind != .title && $0.kind != .unsupported && $0.id != store.view.groupFieldID }
    }

    var body: some View {
        let groups = Grouping.groups(cards, by: store.groupField, today: store.today, keepsEmpty: false)
        let isCompact = sizeClass == .compact
        layout(groups, isCompact: isCompact)
            .cardKeys(store, groups.filter { !collapsed.contains($0.id) }, sideBySide: false, focus: focus)
    }

    @ViewBuilder private func layout(_ groups: [CardGroup], isCompact: Bool) -> some View {
        if isCompact {
            rows(groups, isCompact: true)
        } else {
            GeometryReader { proxy in
                ScrollView(.horizontal) {
                    VStack(spacing: 0) {
                        columnTitles
                        Divider()
                        rows(groups, isCompact: false)
                    }
                    .frame(width: max(proxy.size.width, 420 + fields.reduce(0) { $0 + $1.width }))
                }
            }
        }
    }

    private func rows(_ groups: [CardGroup], isCompact: Bool) -> some View {
        ScrollViewReader { scroll in
            ScrollView { list(groups, isCompact: isCompact) }
                .onChange(of: store.cursor) {
                    // In the middle, because a section's title covers the top row.
                    if store.showsCursor, let cursor = store.cursor { scroll.scrollTo(cursor, anchor: .center) }
                }
        }
    }

    private var columnTitles: some View {
        HStack(spacing: 0) {
            Text("Title").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(fields) { Text($0.name).lineLimit(1).frame(width: $0.width, alignment: .leading) }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 18)
        .padding(.vertical, 7)
    }

    private func list(_ groups: [CardGroup], isCompact: Bool) -> some View {
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            ForEach(groups) { group in
                Section {
                    if !collapsed.contains(group.id) {
                        ForEach(group.cards) { card in
                            let place = CardCursor(groupID: group.id, cardID: card.id)
                            Button { store.openCard(card.id, in: group.id) } label: {
                                Group {
                                    if isCompact { CompactRow(card: card, project: project, fields: fields) } else { row(card) }
                                }
                                .background(.tint.opacity(store.showsCursor && store.cursor == place ? 0.2 : 0))
                            }
                            .id(place)
                            .buttonStyle(.plain)
                            .contextMenu { CardMenu(store: store, project: project, card: card) }
                            Divider().padding(.leading, 18)
                        }
                    }
                } header: {
                    if store.groupField != nil { header(group) }
                }
            }
        }
        .padding(.bottom, 60)
    }

    private func header(_ group: CardGroup) -> some View {
        Button {
            if collapsed.remove(group.id) == nil { collapsed.insert(group.id) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(collapsed.contains(group.id) ? 0 : 90))
                if let color = group.color { Circle().fill(Color(gitHub: color)).frame(width: 9, height: 9) }
                Text(group.title).fontWeight(.semibold).lineLimit(1)
                Text(group.cards.count, format: .number).foregroundStyle(.secondary).monospacedDigit()
                if let iteration = group.iteration { Text(iteration.dates).font(.caption).foregroundStyle(.secondary) }
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(.bar)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(collapsed.contains(group.id) ? "Closed" : "Open")
    }

    private func row(_ card: Card) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: card.icon).foregroundStyle(card.iconColor).accessibilityLabel(card.stateName)
                Text(card.title).lineLimit(1)
                if let number = card.number { Text("#\(String(number))").foregroundStyle(.secondary).monospacedDigit() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 12)
            ForEach(fields) { field in
                // An empty cell still has to hold its column open.
                ZStack { FieldCell(card: card, field: field) }
                    .frame(width: field.width - 12, alignment: .leading).clipped().padding(.trailing, 12)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(store.openCardID == card.id ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(.clear))
        .contentShape(.rect)
    }
}

private struct CompactRow: View {
    var card: Card
    var project: Project
    var fields: [Field]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: card.icon).foregroundStyle(card.iconColor).accessibilityLabel(card.stateName)
            VStack(alignment: .leading, spacing: 5) {
                Text(card.title).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 10) {
                    if let number = card.number { Text("#\(String(number))").foregroundStyle(.secondary) }
                    ForEach(fields.filter { $0.isCustom && card.values[$0.id] != nil }.prefix(3)) { FieldCell(card: card, field: $0) }
                }
                .font(.caption)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .contentShape(.rect)
    }
}

/// One value, as plain text or tags.
struct FieldCell: View {
    var card: Card
    var field: Field

    var body: some View {
        switch field.kind {
        case .singleSelect: if let option = card.option(in: field) { OptionTag(name: option.name, color: option.color, isFlag: field.isPriority) }
        case .type: if let type = card.type { OptionTag(name: type.name, color: type.color) }
        case .labels: HStack(spacing: 4) { ForEach(card.labels.prefix(2)) { LabelTag(label: $0) } }
        case .assignees: HStack(spacing: 4) { ForEach(card.assignees.prefix(4)) { Avatar(person: $0) } }
        case .pullRequests: Text(card.pullRequests.map { "#\($0.number)" }.joined(separator: " ")).lineLimit(1).foregroundStyle(.secondary)
        default: if let text { Text(text).lineLimit(1).monospacedDigit() }
        }
    }

    private var text: String? {
        switch field.kind {
        case .number: card.number(in: field)?.short
        case .date: card.date(in: field)?.formatted()
        case .iteration: card.iteration(in: field)?.title
        case .text: if case .text(let text) = card.values[field.id] { text } else { nil }
        case .repository: card.shortRepository
        case .milestone: card.milestone
        case .parent: card.parent?.title
        case .subIssues: card.subIssues > 0 ? "\(card.subIssuesDone) of \(card.subIssues)" : nil
        case .created: card.created?.formatted(date: .abbreviated, time: .omitted)
        case .updated: card.updated?.formatted(.relative(presentation: .named))
        case .closed: card.closed?.formatted(date: .abbreviated, time: .omitted)
        default: nil
        }
    }
}

private extension Field {
    /// How wide its table column is.
    var width: CGFloat {
        switch kind {
        case .number: 90
        case .labels, .parent, .text: 220
        case .assignees: 110
        default: 140
        }
    }
}
