import SwiftUI

/// Work over time: sprints across the top, cards as bars below. Dragging a bar plans it into another sprint.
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
    @AppStorage("showsUnscheduled") private var showsUnscheduled = true
    @State private var position = ScrollPosition(edge: .leading)
    @State private var isTargeted = false

    private let barHeight: CGFloat = 34
    private let headerHeight: CGFloat = 102
    private let labelWidth: CGFloat = 170

    var body: some View {
        let plan = RoadmapPlan(cards, project: project, groupedBy: store.groupField, today: store.today, labelDays: Int(labelWidth / zoom.dayWidth))
        let width = CGFloat(plan.days) * zoom.dayWidth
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
                    .dropDestination(for: String.self) { ids, location in drop(ids, at: location.x, plan) } isTargeted: { isTargeted = $0 }
                }
            }
            .scrollPosition($position)
            .onChange(of: zoom) { showToday(plan) }
            .task(id: plan.start) {
                // Scrolling only works once the timeline has its full width, a moment after it appears.
                try? await Task.sleep(for: .milliseconds(80))
                if !Task.isCancelled, !position.isPositionedByUser { showToday(plan) }
            }
            tray(plan)
        }
    }

    private func showToday(_ plan: RoadmapPlan) {
        let current = project.iterationField?.iterations.current(on: store.today)?.start ?? store.today
        position.scrollTo(x: max(0, CGFloat(plan.offset(of: current)) * zoom.dayWidth - 24))
    }

    private func x(_ day: CalendarDay, _ plan: RoadmapPlan) -> CGFloat { CGFloat(plan.offset(of: day)) * zoom.dayWidth }

    private func iterations(_ plan: RoadmapPlan) -> [Iteration] {
        project.iterationField?.iterations.filter { $0.end > plan.start && $0.start < plan.end } ?? []
    }

    private func drop(_ ids: [String], at x: CGFloat, _ plan: RoadmapPlan) -> Bool {
        guard project.canEdit else { return false }
        let day = plan.start.adding(days: Int(x / zoom.dayWidth))
        for card in ids.compactMap({ store.card($0) }) {
            for edit in RoadmapPlan.edits(moving: card, to: day, in: project) { store.apply(edit, to: card.id) }
        }
        return true
    }

    // MARK: Header

    private func header(_ plan: RoadmapPlan) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(plan.months, id: \.self) { month in
                Text(month.utcDate.formatted(Date.FormatStyle(timeZone: .gmt).month(.wide).year()))
                    .font(.callout.weight(.semibold))
                    .fixedSize()
                    .offset(x: max(0, x(month, plan)) + 8, y: 8)
            }
            let iterations = iterations(plan)
            ForEach(iterations) { iteration in
                sprint(iteration)
                    .frame(width: CGFloat(iteration.days) * zoom.dayWidth - 6, alignment: .leading)
                    .offset(x: x(iteration.start, plan) + 3, y: 34)
            }
            if iterations.isEmpty { weeks(plan) }
        }
    }

    private func sprint(_ iteration: Iteration) -> some View {
        let isCurrent = iteration.contains(store.today)
        return Button { showSprint(iteration) } label: {
            Group {
                if zoom == .quarters {
                    Text(iteration.title).font(.caption).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(iteration.title).font(.callout.weight(.semibold)).lineLimit(1)
                        SprintProgress(store: store, iteration: iteration)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(isCurrent ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.quaternary.opacity(0.4)), in: .rect(cornerRadius: 10))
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
                .offset(x: CGFloat(offset) * zoom.dayWidth + 8, y: 60)
        }
    }

    // MARK: Rows

    private func bands(_ plan: RoadmapPlan) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(iterations(plan).enumerated()), id: \.element.id) { index, iteration in
                Rectangle()
                    .fill(iteration.contains(store.today) ? AnyShapeStyle(.tint.opacity(0.07)) : AnyShapeStyle(.quaternary.opacity(index.isMultiple(of: 2) ? 0.25 : 0)))
                    .frame(width: CGFloat(iteration.days) * zoom.dayWidth)
                    .offset(x: x(iteration.start, plan))
            }
            Rectangle().fill(.red.opacity(0.7)).frame(width: 1.5)
                .offset(x: x(store.today, plan) + zoom.dayWidth / 2)
                .accessibilityHidden(true)
        }
        .frame(maxHeight: .infinity)
    }

    private func rowView(_ row: RoadmapPlan.Row, _ plan: RoadmapPlan, _ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if store.groupField != nil {
                HStack(spacing: 7) {
                    if let color = row.group.color { Circle().fill(Color(gitHub: color)).frame(width: 9, height: 9) }
                    Text(row.group.title).font(.callout.weight(.semibold)).lineLimit(1)
                    Text(row.group.cards.count, format: .number).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .fixedSize()
                // Stays in sight while the timeline scrolls underneath.
                .visualEffect { content, proxy in
                    content.offset(x: max(0, -proxy.frame(in: .scrollView(axis: .horizontal)).minX))
                }
                .accessibilityAddTraits(.isHeader)
            }
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(row.bars) { bar in
                    let width = max(CGFloat(bar.days) * zoom.dayWidth - 6, 14)
                    self.bar(bar, width: width)
                        .frame(height: barHeight - 4)
                        .offset(x: x(bar.start, plan) + 3, y: CGFloat(bar.lane) * barHeight)
                }
            }
            .frame(width: width, height: CGFloat(row.lanes) * barHeight)
            .padding(.bottom, 8)
            Divider()
        }
    }

    private func bar(_ bar: RoadmapPlan.Bar, width: CGFloat) -> some View {
        // A short bar is drawn at its true length, with its title beside it.
        let isShort = width < labelWidth / 2
        let color = Color(gitHub: bar.card.option(in: project.statusField)?.color)
        let isOpen = store.openCardID == bar.card.id
        return Button { store.openCardID = bar.card.id } label: {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Capsule().fill(color).frame(width: 4)
                    if !isShort {
                        title(bar.card).visualEffect { content, proxy in
                            // Keeps the title of a long bar in sight when its start has scrolled away.
                            let hidden = 12 - proxy.frame(in: .scrollView(axis: .horizontal)).minX
                            return content.offset(x: min(max(0, hidden), max(0, width - 140)))
                        }
                    }
                    Spacer(minLength: 0)
                    if !isShort, let person = bar.card.assignees.first { Avatar(person: person, size: 18) }
                }
                .padding(.horizontal, isShort ? 4 : 6)
                .padding(.vertical, 5)
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .background(isShort ? AnyShapeStyle(color.opacity(0.25)) : AnyShapeStyle(Color.surface), in: .rect(cornerRadius: isShort ? 6 : 9))
                .overlay {
                    RoundedRectangle(cornerRadius: isShort ? 6 : 9)
                        .strokeBorder(isOpen ? AnyShapeStyle(.tint) : AnyShapeStyle(color.opacity(0.45)), lineWidth: isOpen ? 2 : 1)
                }
                if isShort { title(bar.card).frame(width: max(labelWidth - width - 12, 60), alignment: .leading) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .draggable(bar.card.id)
        .contextMenu { CardMenu(store: store, project: project, card: bar.card) }
        .help(bar.card.title)
        .accessibilityLabel("\(bar.card.title), \(bar.start.formatted()) to \(bar.end.adding(days: -1).formatted())")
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
                    Button { showsUnscheduled.toggle() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: showsUnscheduled ? "chevron.down" : "chevron.up").font(.caption.bold())
                            Text("Not planned yet").fontWeight(.semibold)
                            Text(plan.unscheduled.count, format: .number).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                controls(plan)
            }
            .padding(.horizontal, 16)
            if showsUnscheduled, !plan.unscheduled.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(plan.unscheduled) { card in
                            Button { store.openCardID = card.id } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: card.icon).foregroundStyle(card.iconColor)
                                    Text(card.title).lineLimit(1).frame(maxWidth: 220, alignment: .leading).fixedSize()
                                }
                                .font(.callout)
                                .padding(.horizontal, 10)
                                .frame(height: 34)
                                .background(Color.surface, in: .rect(cornerRadius: 9))
                                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.separator) }
                            }
                            .buttonStyle(.plain)
                            .draggable(card.id)
                            .contextMenu { CardMenu(store: store, project: project, card: card) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .frame(height: 38)
                .scrollIndicators(.hidden)
            }
        }
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func controls(_ plan: RoadmapPlan) -> some View {
        HStack(spacing: 8) {
            Button("Today") { withAnimation { showToday(plan) } }.buttonStyle(.glass)
            Menu {
                Picker("Zoom", selection: $zoom) { ForEach(Zoom.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.inline)
            } label: {
                Label(zoom.rawValue, systemImage: "plus.magnifyingglass")
            }
            .menuStyle(.button)
            .buttonStyle(.glass)
        }
        .fixedSize()
    }
}
