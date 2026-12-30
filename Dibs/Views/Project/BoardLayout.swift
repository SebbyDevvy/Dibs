import SwiftUI

struct BoardLayout: View {
    var store: BoardStore
    var project: Project
    var cards: [Card]
    var focus: FocusState<ProjectFocus?>.Binding

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let field = store.columnField
        let groups = Grouping.groups(cards, by: field, today: store.today, keepsEmpty: true)
        let face = CardFace(project: project, view: store.view, columns: field, cards: store.cards)
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(groups) { group in
                        BoardColumn(store: store, project: project, group: group, field: field, face: face)
                            .modifier(ColumnWidth(isCompact: sizeClass == .compact))
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 12)
            }
            .onChange(of: store.cursor) {
                if store.showsCursor, let cursor = store.cursor { withAnimation(Animation.default.unless(reduceMotion)) { scroll.scrollTo(cursor.groupID) } }
            }
        }
        .cardKeys(store, groups, sideBySide: true, focus: focus)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: sizeClass == .compact ? .always : .never))
    }
}

private struct ColumnWidth: ViewModifier {
    var isCompact: Bool

    func body(content: Content) -> some View {
        if isCompact {
            // Leaves the edge of the next column showing, so it's clear there's more.
            content.containerRelativeFrame(.horizontal) { width, _ in width * 0.88 }
        } else {
            content.frame(width: 300)
        }
    }
}

private struct BoardColumn: View {
    var store: BoardStore
    var project: Project
    var group: CardGroup
    var field: Field?
    var face: CardFace

    @State private var isTargeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canDrop: Bool { project.canEdit && group.value != .fixed }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: Space.gap) {
                        ForEach(group.cards) { card in cell(card) }
                    }
                    .padding(.horizontal, Space.inset)
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.never)
                // Also at first, because the keys can reach a column that wasn't drawn yet.
                .onChange(of: store.cursor, initial: true) {
                    if store.showsCursor, let cursor = store.cursor, cursor.groupID == group.id { scroll.scrollTo(cursor.cardID) }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.quaternary.opacity(isTargeted ? 0.75 : 0.35), in: .rect(cornerRadius: Radius.container))
        .dropDestination(for: String.self) { ids, _ in
            guard canDrop else { return false }
            for id in ids { store.drop(id, in: group, by: field) }
            return true
        } isTargeted: { isTargeted = $0 && canDrop }
        .cardDrop(isAllowed: canDrop)
        .animation(Animation.easeOut(duration: 0.15).unless(reduceMotion), value: isTargeted)
    }

    private func cell(_ card: Card) -> some View {
        Button { store.openCard(card.id, in: group.id) } label: {
            CardView(card: card, face: face, isOpen: store.openCardID == card.id,
                     hasCursor: store.showsCursor && store.cursor == CardCursor(groupID: group.id, cardID: card.id))
        }
        .cardButton()
        .cardDrag(card.id)
        .contextMenu { CardMenu(store: store, project: project, card: card) }
        .modifier(DropAbove(isEnabled: project.canEdit) { ids in
            for id in ids { store.drop(id, in: group, by: field, before: card.id) }
        })
    }

    private var points: Double { group.cards.reduce(0) { $0 + ($1.number(in: project.estimateField) ?? 0) } }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Space.gap) {
                if let color = group.color { Circle().fill(Color(gitHub: color)).frame(width: 10, height: 10) }
                Text(group.title).font(.headline).lineLimit(1)
                Text(group.cards.count, format: .number).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if points > 0 {
                    Text(points.short).font(.callout).foregroundStyle(.secondary)
                        .help("Total \(project.estimateField?.name.lowercased() ?? "points")")
                        .accessibilityLabel("\(points.short) \(project.estimateField?.name.lowercased() ?? "points")")
                }
            }
            .monospacedDigit()
            if let iteration = group.iteration { SprintProgress(store: store, iteration: iteration) }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Dates and progress of an iteration.
struct SprintProgress: View {
    var store: BoardStore
    var iteration: Iteration

    var body: some View {
        let summary = store.summary(of: iteration)
        let isCurrent = iteration.contains(store.today)
        VStack(alignment: .leading, spacing: Space.tight) {
            HStack(spacing: Space.tight) {
                if isCurrent {
                    let days = iteration.end.days(since: store.today)
                    let left = Text("\(days) day\(days == 1 ? "" : "s") left").foregroundStyle(.tint)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.tight) { Text(iteration.dates); Text("·"); left }
                        left
                    }
                } else {
                    Text(iteration.dates)
                }
                Spacer(minLength: 4)
                Text(summary.points > 0 ? "\(summary.pointsDone.short)/\(summary.points.short)" : "\(summary.cardsDone)/\(summary.cards)")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
            ProgressBar(value: summary.progress)
        }
    }
}

/// Shows a line above a card while another one is held over it.
private struct DropAbove: ViewModifier {
    var isEnabled: Bool
    var perform: ([String]) -> Void
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if isTargeted { Capsule().fill(.tint).frame(height: 3).offset(y: -6) }
            }
            .dropDestination(for: String.self) { ids, _ in
                guard isEnabled else { return false }
                perform(ids)
                return true
            } isTargeted: { isTargeted = $0 && isEnabled }
            .cardDrop(isAllowed: isEnabled)
    }
}
