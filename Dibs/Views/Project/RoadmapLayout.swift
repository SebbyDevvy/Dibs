import SwiftUI

/// Work over time. Sprints run across the top. Each group is one bar with its progress, and opens to show its cards.
/// Dragging a card plans it into another sprint.
struct RoadmapLayout: View {
    var store: BoardStore
    var project: Project
    var cards: [Card]

    enum Zoom: String, CaseIterable, Identifiable {
        case weeks = "Weeks", months = "Months", quarters = "Quarters"
        var id: Self { self }
        var dayWidth: CGFloat {
            switch self {
            case .weeks: 26
            case .months: 14
            case .quarters: 6
            }
        }
    }

    @AppStorage("roadmapZoom") private var zoom = Zoom.months
    @AppStorage("showsUnscheduled") private var showsUnscheduled = false
    @AppStorage("expandsRoadmap") private var expandsAll = false
    /// Groups that differ from `expandsAll`.
    @State private var exceptions: Set<String> = []
    @State private var position = ScrollPosition(edge: .leading)
    @State private var visible = VisibleX()
    @State private var target = DropTarget()
    /// A small window, or an open card beside the roadmap.
    @State private var isNarrow = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private let barHeight: CGFloat = 34
    private let labelWidth: CGFloat = 170

    /// On a wide screen names have their own column. On a phone they sit above the bars.
    private var isWide: Bool {
        #if os(iOS)
        sizeClass == .regular
        #else
        true
        #endif
    }

    private var hasSummaries: Bool { RoadmapPlan.summarizes(store.groupField, in: project) }
    private var column: CGFloat { isWide && store.groupField != nil ? (isNarrow ? 190 : 260) : 0 }
    private var headerHeight: CGFloat { zoom == .quarters ? 74 : 102 }
    private var titleHeight: CGFloat { isWide ? 58 : 46 }

    var body: some View {
        let plan = RoadmapPlan(cards, all: store.cards, project: project, groupedBy: store.groupField, today: store.today, labelDays: Int(labelWidth / zoom.dayWidth))
        let width = column + CGFloat(plan.days) * zoom.dayWidth
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    header(plan).frame(width: width, height: headerHeight, alignment: .topLeading)
                    Divider()
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(plan.rows) { row in rowView(row, plan, width) }
                        }
                        .frame(width: width, alignment: .topLeading)
                        .padding(.bottom, 40)
                    }
                    .frame(width: width)
                    .background(alignment: .topLeading) { bands(plan) }
                    .dropDestination(for: String.self, isEnabled: project.canEdit) { ids, session in drop(ids, at: session.location.x, plan) }
                    .cardDrop(isAllowed: project.canEdit)
                    .modifier(DropFeedback { x in target.show(x.flatMap { span(at: $0, plan) }) })
                }
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { visible.start = $1 }
            .onChange(of: zoom) { showToday(plan) }
            .task(id: plan.start) {
                // Scrolling only works once the timeline has its full width, a moment after it appears.
                try? await Task.sleep(for: .milliseconds(80))
                if !Task.isCancelled, !position.isPositionedByUser { showToday(plan) }
            }
            tray(plan)
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 720 } action: { isNarrow = $0 }
    }

    // MARK: Places

    private func x(_ day: CalendarDay, _ plan: RoadmapPlan) -> CGFloat { column + CGFloat(plan.offset(of: day)) * zoom.dayWidth }

    private func show(_ day: CalendarDay, _ plan: RoadmapPlan) { position.scrollTo(x: max(0, x(day, plan) - column - 24)) }

    private func showToday(_ plan: RoadmapPlan) {
        show(project.iterationField?.iterations.current(on: store.today)?.start ?? store.today, plan)
    }

    private func iterations(_ plan: RoadmapPlan) -> [Iteration] {
        project.iterationField?.iterations.filter { $0.end > plan.start && $0.start < plan.end } ?? []
    }

    /// The day under the pointer. The names' column covers part of the timeline, and isn't a day.
    private func day(at x: CGFloat, _ plan: RoadmapPlan) -> CalendarDay? {
        guard x - visible.start >= column else { return nil }
        return plan.start.adding(days: Int((x - column) / zoom.dayWidth))
    }

    /// Where a card dropped here would go: a whole sprint, or a single day without one.
    private func span(at x: CGFloat, _ plan: RoadmapPlan) -> DropTarget.Span? {
        guard let day = day(at: x, plan) else { return nil }
        if let sprint = project.iterationField?.iterations.first(where: { $0.contains(day) }) {
            return .init(x: self.x(sprint.start, plan), width: CGFloat(sprint.days) * zoom.dayWidth, title: sprint.title)
        }
        guard project.iterationField == nil, project.roadmapDates.end ?? project.roadmapDates.start != nil else { return nil }
        return .init(x: self.x(day, plan), width: zoom.dayWidth, title: day.formatted())
    }

    private func drop(_ ids: [String], at x: CGFloat, _ plan: RoadmapPlan) {
        target.show(nil)
        guard let day = day(at: x, plan) else { return }
        for card in ids.compactMap({ store.card($0) }) {
            for edit in RoadmapPlan.edits(moving: card, to: day, in: project) { store.apply(edit, to: card.id) }
        }
    }

    // MARK: Header

    private func header(_ plan: RoadmapPlan) -> some View {
        ZStack(alignment: .topLeading) {
            let months = plan.months
            ForEach(Array(months.enumerated()), id: \.element) { index, month in
                let start = max(column, x(month, plan))
                let end = index + 1 < months.count ? x(months[index + 1], plan) : x(plan.end, plan)
                Text(month.utcDate.formatted(Date.FormatStyle(timeZone: .gmt).month(.wide).year()))
                    .font(.callout.weight(.semibold))
                    .fixedSize()
                    .visualEffect { [column] content, proxy in
                        // Stays in sight until the next month pushes it away.
                        let hidden = column + 10 - proxy.frame(in: .scrollView(axis: .horizontal)).minX
                        return content.offset(x: min(max(0, hidden), max(0, end - start - proxy.size.width - 20)))
                    }
                    .offset(x: start + 10, y: 8)
            }
            let iterations = iterations(plan)
            ForEach(iterations) { iteration in
                sprint(iteration)
                    .frame(width: CGFloat(iteration.days) * zoom.dayWidth - 6, alignment: .leading)
                    .offset(x: x(iteration.start, plan) + 3, y: 34)
            }
            if iterations.isEmpty { weeks(plan) }
            if column > 0 { corner(plan) }
        }
    }

    private func corner(_ plan: RoadmapPlan) -> some View {
        HStack(spacing: 6) {
            Text(store.groupField?.name ?? "").fontWeight(.semibold).lineLimit(1)
            Text(plan.rows.count, format: .number).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if hasSummaries { expandButton }
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .frame(width: column, height: headerHeight, alignment: .bottom)
        .background(Color.page)
        .overlay(alignment: .trailing) { edge }
        .modifier(Pinned())
    }

    private var edge: some View { Rectangle().fill(.separator).frame(width: 1) }

    private var expandButton: some View {
        Button(expandsAll ? "Close All" : "Open All", systemImage: expandsAll ? "rectangle.compress.vertical" : "rectangle.expand.vertical") {
            withAnimation(Animation.snappy.unless(reduceMotion)) {
                expandsAll.toggle()
                exceptions = []
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help(expandsAll ? "Show only the totals" : "Show every card")
    }

    private func sprint(_ iteration: Iteration) -> some View {
        let isCurrent = iteration.contains(store.today)
        return Button { showSprint(iteration) } label: {
            Group {
                if zoom == .quarters {
                    Text(iteration.title).font(.caption).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(iteration.title).font(.callout.weight(.semibold)).lineLimit(1)
                        SprintProgress(store: store, iteration: iteration)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(isCurrent ? .accent(.soft) : AnyShapeStyle(.quaternary.opacity(0.4)), in: .rect(cornerRadius: Radius.card))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Show this sprint as a board")
        .accessibilityHint("Shows this sprint as a board")
    }

    private func showSprint(_ iteration: Iteration) {
        guard let field = project.iterationField, let board = project.builtInViews.first else { return }
        store.open(board)
        store.facets.selected[Field.key(field.name)] = [iteration.title]
    }

    /// Without sprints, the start of each week gives a sense of scale.
    private func weeks(_ plan: RoadmapPlan) -> some View {
        ForEach(Array(stride(from: 0, to: plan.days, by: zoom == .quarters ? 14 : 7)), id: \.self) { offset in
            Text(plan.start.adding(days: offset).formatted())
                .font(.caption).foregroundStyle(.secondary).fixedSize()
                .offset(x: column + CGFloat(offset) * zoom.dayWidth + 8, y: headerHeight - 28)
        }
    }

    private func bands(_ plan: RoadmapPlan) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(iterations(plan).enumerated()), id: \.element.id) { index, iteration in
                Rectangle()
                    .fill(iteration.contains(store.today) ? .accent(.faint) : AnyShapeStyle(.quaternary.opacity(index.isMultiple(of: 2) ? 0.25 : 0)))
                    .frame(width: CGFloat(iteration.days) * zoom.dayWidth)
                    .offset(x: x(iteration.start, plan))
            }
            // Fainter on a phone, where names sit on top of it.
            Rectangle().fill(.red.opacity(column > 0 ? 0.7 : 0.3)).frame(width: 1.5)
                .overlay(alignment: .top) { Circle().fill(.red).frame(width: 7, height: 7).offset(y: -3) }
                .offset(x: x(store.today, plan) + zoom.dayWidth / 2)
                .accessibilityHidden(true)
            DropBand(target: target)
            if column > 0 { Color.page.overlay(alignment: .trailing) { edge }.frame(width: column).modifier(Pinned()) }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: Rows

    private func isExpanded(_ row: RoadmapPlan.Row) -> Bool {
        // A search should show what it found.
        row.summary == nil || !store.search.isEmpty || expandsAll != exceptions.contains(row.id)
    }

    private func toggle(_ row: RoadmapPlan.Row) {
        withAnimation(Animation.snappy.unless(reduceMotion)) { exceptions.formSymmetricDifference([row.id]) }
    }

    private func rowView(_ row: RoadmapPlan.Row, _ plan: RoadmapPlan, _ width: CGFloat) -> some View {
        let isExpanded = isExpanded(row)
        // The first line holds the total. Without one, a wide screen's cards start beside the name.
        let hasTitle = store.groupField != nil
        let summaryTop: CGFloat = isWide ? 0 : titleHeight
        let summaryHeight: CGFloat = row.summary == nil ? 0 : isWide ? titleHeight : 36
        let barsTop = row.summary != nil ? summaryTop + summaryHeight : hasTitle && !isWide ? titleHeight - 12 : 8
        let barsHeight = isExpanded ? CGFloat(row.lanes) * barHeight + 8 : 0
        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color.clear
                if let summary = row.summary {
                    summaryBar(row, summary, plan).frame(height: 24).offset(x: x(summary.start, plan) + 3, y: summaryTop + (summaryHeight - 24) / 2 - (isWide ? 0 : 4))
                    jump(summary, plan).frame(height: 28).offset(y: summaryTop + (summaryHeight - 28) / 2 - (isWide ? 0 : 4))
                }
                if isExpanded {
                    ForEach(row.bars) { bar in
                        self.bar(bar, width: max(CGFloat(bar.days) * zoom.dayWidth - 6, 14))
                            .frame(height: barHeight - 4)
                            .offset(x: x(bar.start, plan) + 3, y: barsTop + CGFloat(bar.lane) * barHeight)
                    }
                }
                if hasTitle { title(row, isExpanded: isExpanded) }
            }
            .frame(width: width, height: max(barsTop + barsHeight, hasTitle && isWide ? titleHeight : 0), alignment: .topLeading)
            Divider()
        }
        .clipped()
    }

    /// A group's name and progress. It stays in sight while the timeline scrolls underneath.
    private func title(_ row: RoadmapPlan.Row, isExpanded: Bool) -> some View {
        Button { if row.summary != nil { toggle(row) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.gap) {
                if row.summary != nil {
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                if let color = row.group.color { Circle().fill(Color(gitHub: color)).frame(width: 9, height: 9) }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(row.group.title).fontWeight(.semibold).lineLimit(1)
                        if row.summary == nil { Text(row.group.cards.count, format: .number).foregroundStyle(.secondary) }
                    }
                    .font(.callout)
                    if let summary = row.summary {
                        Text(caption(summary, unplanned: row.unplanned)).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, isWide ? 14 : 12)
            .padding(.top, 10)
            .frame(width: column > 0 ? column : 350, alignment: .topLeading)
            .frame(maxHeight: isWide ? .infinity : titleHeight, alignment: .topLeading)
            .background(column > 0 ? Color.page : .clear)
            .overlay(alignment: .trailing) { if column > 0 { edge } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { if let parent = parent(of: row) { CardMenu(store: store, project: project, card: parent) } }
        .help(row.group.title)
        .modifier(Pinned())
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint(row.summary == nil ? "" : isExpanded ? "Hides its cards" : "Shows its cards")
    }

    private func caption(_ summary: RoadmapPlan.Summary, unplanned: Int) -> String {
        let done = "\(summary.cardsDone) of \(summary.cards) done"
        return unplanned > 0 ? "\(done) · \(unplanned) not planned" : done
    }

    /// The card a group of sub-issues belongs to, when it's in the project too.
    private func parent(of row: RoadmapPlan.Row) -> Card? {
        guard case .parent = store.groupField?.kind else { return nil }
        return store.cards.first { $0.contentID == row.group.id }
    }

    /// A group from its first planned card to its last, filled as far as it's done.
    private func summaryBar(_ row: RoadmapPlan.Row, _ summary: RoadmapPlan.Summary, _ plan: RoadmapPlan) -> some View {
        let parent = parent(of: row)
        let width = max(x(min(summary.end, plan.end), plan) - x(max(summary.start, plan.start), plan) - 6, 14)
        let isDone = summary.progress >= 1
        let style = isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.tint)
        return Button { if let parent { store.openCardID = parent.id } else { toggle(row) } } label: {
            ZStack(alignment: .leading) {
                Rectangle().fill(style).opacity(0.18)
                Rectangle().fill(style).opacity(0.45).frame(width: width * summary.progress)
                if width > 60 {
                    Text(summary.progress, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .visualEffect { [column] content, proxy in
                            let hidden = column + 12 - proxy.frame(in: .scrollView(axis: .horizontal)).minX
                            return content.offset(x: min(max(0, hidden), max(0, width - proxy.size.width - 20)))
                        }
                        .padding(.leading, 10)
                }
            }
            .frame(width: width)
            .clipShape(.rect(cornerRadius: Radius.control))
            .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(style.opacity(0.5)) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { if let parent { CardMenu(store: store, project: project, card: parent) } }
        .help("\(row.group.title), \(CalendarDay.formatted(from: summary.start, to: summary.end.adding(days: -1)))")
        .accessibilityLabel("\(row.group.title), \(CalendarDay.formatted(from: summary.start, to: summary.end.adding(days: -1)))")
        .accessibilityValue("\(summary.cardsDone) of \(summary.cards) done")
    }

    /// Arrows at the edges that lead to a bar outside the visible part of the timeline.
    private func jump(_ summary: RoadmapPlan.Summary, _ plan: RoadmapPlan) -> some View {
        let (start, end) = (x(summary.start, plan), x(summary.end, plan))
        return ForEach([false, true], id: \.self) { isLater in
            Button { withAnimation(Animation.default.unless(reduceMotion)) { show(isLater ? summary.start : summary.end.adding(days: -14), plan) } } label: {
                HStack(spacing: 4) {
                    if !isLater { Image(systemName: "arrow.left") }
                    Text((isLater ? summary.start : summary.end.adding(days: -1)).formatted())
                    if isLater { Image(systemName: "arrow.right") }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.surface, in: .capsule)
                .overlay { Capsule().strokeBorder(.separator) }
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .help("Go to its bar")
            .visualEffect { [column] content, proxy in
                let left = -proxy.frame(in: .scrollView(axis: .horizontal)).minX
                let right = left + (proxy.bounds(of: .scrollView(axis: .horizontal))?.width ?? 0)
                let isHidden = isLater ? start > right - 12 : end < left + column + 12
                // Far away rather than transparent, so it can't be clicked by accident.
                return content.offset(x: !isHidden ? -10_000 : isLater ? right - proxy.size.width - 10 : left + column + 10)
            }
        }
    }

    private func bar(_ bar: RoadmapPlan.Bar, width: CGFloat) -> some View {
        // A short bar is drawn at its true length, with its title beside it.
        let isShort = width < labelWidth / 2
        let status = bar.card.option(in: project.statusField)
        let color = Color(gitHub: status?.color)
        let shape = RoundedRectangle(cornerRadius: isShort ? Radius.small : Radius.control)
        let isOpen = store.openCardID == bar.card.id
        return Button { store.openCardID = bar.card.id } label: {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Capsule().fill(color).frame(width: 4)
                    if !isShort {
                        title(bar.card).visualEffect { [column] content, proxy in
                            // Keeps the title of a long bar in sight when its start has scrolled away.
                            let hidden = column + 12 - proxy.frame(in: .scrollView(axis: .horizontal)).minX
                            return content.offset(x: min(max(0, hidden), max(0, width - 140)))
                        }
                    }
                    Spacer(minLength: 0)
                    if !isShort, let person = bar.card.assignees.first { Avatar(person: person, size: 18) }
                }
                .padding(.horizontal, isShort ? 4 : 6)
                .padding(.vertical, 4)
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .clipped()
                // A bar wears its status, in the color the board's columns use, so a row shows at a glance what's moving.
                // The surface underneath keeps the grid from showing through.
                .background(color.opacity(isShort ? 0.3 : 0.16), in: shape)
                .background(Color.surface, in: shape)
                .overlay { shape.strokeBorder(isOpen ? AnyShapeStyle(.tint) : AnyShapeStyle(color.opacity(0.45)), lineWidth: isOpen ? Accent.outline : 1) }
                if isShort { title(bar.card).frame(width: max(labelWidth - width - 12, 60), alignment: .leading) }
            }
            .contentShape(.rect)
        }
        .cardButton()
        .cardDrag(bar.card.id)
        .contextMenu { CardMenu(store: store, project: project, card: bar.card) }
        // The color isn't the only thing that says so.
        .help(status.map { "\(bar.card.title), \($0.name)" } ?? bar.card.title)
        .accessibilityLabel("\(bar.card.title), \(bar.start.formatted()) to \(bar.end.adding(days: -1).formatted())")
        .accessibilityValue(status?.name ?? "")
    }

    private func title(_ card: Card) -> some View {
        Text(card.title).font(.callout).lineLimit(1)
            .strikethrough(!card.isOpen, color: .secondary)
            .foregroundStyle(card.isOpen ? .primary : .secondary)
    }

    // MARK: Unscheduled

    @ViewBuilder private func tray(_ plan: RoadmapPlan) -> some View {
        Divider()
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !plan.unscheduled.isEmpty {
                    Button { withAnimation(Animation.snappy.unless(reduceMotion)) { showsUnscheduled.toggle() } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: showsUnscheduled ? "chevron.down" : "chevron.up").font(.caption.bold())
                            Text("Not planned").fontWeight(.semibold)
                            Text(plan.unscheduled.count, format: .number).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .contentShape(.rect)
                        // The button's own fade would make the title slide to its new place.
                        .transaction { if reduceMotion { $0.animation = nil } }
                    }
                    .buttonStyle(.plain)
                    .help("Drag a card from here onto a sprint to plan it")
                }
                Spacer()
                controls(plan)
            }
            .padding(.horizontal, Space.page)
            if showsUnscheduled, !plan.unscheduled.isEmpty {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 8)], spacing: 8) {
                        ForEach(plan.unscheduled) { waiting($0) }
                    }
                    .padding(.horizontal, Space.page)
                }
                .frame(maxHeight: 164)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func waiting(_ card: Card) -> some View {
        Button { store.openCardID = card.id } label: {
            HStack(spacing: 6) {
                Image(systemName: card.icon).foregroundStyle(card.iconColor)
                Text(card.title).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 0)
                if let parent = card.parent { Text(parent.title).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(Color.surface, in: .rect(cornerRadius: Radius.control))
            .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(.separator) }
            .contentShape(.rect)
        }
        .cardButton()
        .cardDrag(card.id)
        .contextMenu { CardMenu(store: store, project: project, card: card) }
        .help(card.title)
    }

    private func controls(_ plan: RoadmapPlan) -> some View {
        HStack(spacing: 8) {
            if hasSummaries, column == 0 { expandButton }
            Button("Today") { withAnimation(Animation.default.unless(reduceMotion)) { showToday(plan) } }.buttonStyle(.glass)
            Menu {
                Picker("Zoom", selection: $zoom) { ForEach(Zoom.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.inline)
            } label: {
                if isWide { Label(zoom.rawValue, systemImage: "plus.magnifyingglass") } else { Image(systemName: "plus.magnifyingglass").accessibilityLabel("Zoom") }
            }
            .menuStyle(.button)
            .buttonStyle(.glass)
        }
        .fixedSize()
    }
}

/// How far the timeline has scrolled. Not observed, because only a drop needs it.
private final class VisibleX {
    var start: CGFloat = 0
}

/// Where a dragged card would land. Its own object, so a drag redraws the band and not the whole roadmap.
@Observable private final class DropTarget {
    struct Span: Equatable {
        var x: CGFloat
        var width: CGFloat
        var title: String
    }

    private(set) var span: Span?
    func show(_ new: Span?) { if span != new { span = new } }
}

/// Reports where a dragged card is, and nil when it leaves. Systems before 27 don't say, so there the band doesn't show.
private struct DropFeedback: ViewModifier {
    var update: (CGFloat?) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 27, macOS 27, *) {
            content.onDropSessionUpdated { session in
                switch session.phase {
                case .entering, .active: update(session.location.x)
                default: update(nil)
                }
            }
        } else {
            content
        }
    }
}

private struct DropBand: View {
    var target: DropTarget

    var body: some View {
        if let span = target.span {
            Rectangle().fill(.accent(.strong))
                .overlay { Rectangle().strokeBorder(.tint, lineWidth: 2) }
                .frame(width: span.width)
                .offset(x: span.x)
                .accessibilityLabel("Plan into \(span.title)")
        }
    }
}

/// Keeps a view at the leading edge while the timeline scrolls sideways.
private struct Pinned: ViewModifier {
    func body(content: Content) -> some View {
        content.visualEffect { content, proxy in
            content.offset(x: max(0, -proxy.frame(in: .scrollView(axis: .horizontal)).minX))
        }
    }
}
