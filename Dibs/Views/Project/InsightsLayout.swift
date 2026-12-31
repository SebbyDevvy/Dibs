import Charts
import SwiftUI

/// How the sprints are going: the work left in one of them day by day, and how much each of them got done.
struct InsightsLayout: View {
    var store: BoardStore
    var project: Project
    var cards: [Card]

    /// The sprint on show. Until one is picked, that's the current one.
    @State private var chosen: String?
    @State private var width: CGFloat = 1000

    /// As far apart as a board's columns.
    private static let panelGap: CGFloat = 12

    /// Room for the two charts side by side.
    private var isWide: Bool { width >= 860 }

    var body: some View {
        let report = SprintReport(cards: cards, project: project, today: store.today)
        if let sprint = report.sprints.first(where: { $0.id == chosen }) ?? report.featured {
            let burndown = report.burndown(of: sprint)
            let charts = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: Self.panelGap)) : AnyLayout(VStackLayout(spacing: Self.panelGap))
            ScrollView {
                VStack(alignment: .leading, spacing: Self.panelGap) {
                    header(sprint, report)
                    facts(sprint, report, burndown)
                    charts {
                        BurndownPanel(report: report, sprint: sprint, burndown: burndown)
                        PacePanel(report: report, selected: sprint.id) { chosen = $0 }
                    }
                    openCards(sprint, report)
                    Text("Counted from the cards as they are now. GitHub keeps no history of a project, so a card moved to a later sprint no longer counts for the one it left.")
                        .font(.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(Space.page)
                .frame(maxWidth: 1200, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        } else {
            ContentUnavailableView(
                "No sprints yet", systemImage: "chart.xyaxis.line",
                description: Text("Add an iteration field to the project on GitHub, and this shows how each sprint goes.")
            )
        }
    }

    // MARK: Which sprint

    private func header(_ sprint: SprintReport.Sprint, _ report: SprintReport) -> some View {
        let line = isWide ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        return line {
            QuietMenu {
                Picker("Sprint", selection: Binding { sprint.id } set: { chosen = $0 }) {
                    // Newest first, because that's the one people come for.
                    ForEach(report.sprints.reversed()) { other in
                        Text(other.id == report.current?.id ? "\(other.iteration.title), current" : other.iteration.title).tag(other.id)
                    }
                }
                .pickerStyle(.inline)
            } value: {
                Text(sprint.iteration.title).font(.title2.bold()).lineLimit(1)
            }
            .accessibilityLabel("Sprint")
            .accessibilityValue(sprint.iteration.title)
            HStack(spacing: 6) {
                Text(sprint.iteration.dates)
                Text("·")
                Text(phase(sprint, report)).foregroundStyle(sprint.id == report.current?.id ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private func phase(_ sprint: SprintReport.Sprint, _ report: SprintReport) -> String {
        if report.isFinished(sprint) { return "Finished" }
        let isUpcoming = report.isUpcoming(sprint)
        let days = (isUpcoming ? sprint.iteration.start : sprint.iteration.end).days(since: report.today)
        let count = "\(days) day\(days == 1 ? "" : "s")"
        return isUpcoming ? "Starts in \(count)" : "\(count) left"
    }

    // MARK: Numbers

    private func facts(_ sprint: SprintReport.Sprint, _ report: SprintReport, _ burndown: Burndown) -> some View {
        let unit = report.unit == .points ? "points" : "cards"
        let (total, done, left) = (report.total(sprint), report.done(sprint), report.left(sprint))
        let open = sprint.cards.count(where: \.isOpen)
        var facts: [Fact] = []
        if report.isUpcoming(sprint) {
            facts.append(Fact(title: "Planned", value: total.short, caption: unit))
        } else {
            facts.append(Fact(title: "Done", value: "\(done.short) of \(total.short)", caption: unit, progress: total > 0 ? done / total : 0))
            facts.append(Fact(title: "Left", value: left.short, caption: "\(open) card\(open == 1 ? "" : "s") open"))
        }
        if sprint.id == report.current?.id, burndown.scope > 0, let gap = burndown.gap {
            // Half a point either way isn't worth a warning, and nobody plans by the hundredth.
            let size = abs(gap).formatted(.number.precision(.fractionLength(0...1)))
            let value = gap >= 0.5 ? "\(size) behind" : gap <= -0.5 ? "\(size) ahead" : "On track"
            facts.append(Fact(title: "Pace", value: value, caption: "Against getting the same done every day"))
        }
        facts.append(Fact(
            title: "Usually done", value: report.usual?.short ?? "–",
            caption: report.usual == nil ? "Shows once a sprint has finished" : "Average of the last finished sprints"
        ))

        // One row when there's room, and pairs when there isn't.
        let perRow = isWide ? facts.count : 2
        let rows = stride(from: 0, to: facts.count, by: perRow).map { Array(facts[$0..<min($0 + perRow, facts.count)]) }
        return Grid(horizontalSpacing: Self.panelGap, verticalSpacing: Self.panelGap) {
            ForEach(rows, id: \.first?.title) { row in
                GridRow { ForEach(row) { FactTile(fact: $0) } }
            }
        }
    }

    // MARK: What's left to do

    @ViewBuilder private func openCards(_ sprint: SprintReport.Sprint, _ report: SprintReport) -> some View {
        let open = sprint.cards.filter(\.isOpen)
        if !open.isEmpty {
            Panel(title: report.isFinished(sprint) ? "Left open" : "Still open", detail: "\(open.count)") {
                VStack(spacing: 0) {
                    ForEach(open) { card in
                        if card.id != open.first?.id { Divider() }
                        row(card, report)
                    }
                }
            }
        }
    }

    private func row(_ card: Card, _ report: SprintReport) -> some View {
        Button { store.openCardID = card.id } label: {
            HStack(spacing: Space.gap) {
                Image(systemName: card.icon).foregroundStyle(card.iconColor).accessibilityLabel(card.stateName)
                Text(card.title).lineLimit(1)
                Spacer(minLength: 8)
                if isWide, let status = card.option(in: project.statusField) {
                    OptionTag(name: status.name, color: status.color).font(.small).foregroundStyle(.secondary)
                }
                ForEach(card.assignees.prefix(2)) { Avatar(person: $0, size: 18) }
                if report.unit == .points {
                    // Says so when there's no estimate, because that card counts for nothing above.
                    Text(card.number(in: report.estimate)?.short ?? "–").monospacedDigit().foregroundStyle(.secondary)
                        .frame(minWidth: 22, alignment: .trailing)
                        .accessibilityLabel(card.number(in: report.estimate).map { "\($0.short) points" } ?? "No estimate")
                }
            }
            .padding(Space.gap)
            .background(.accent(store.openCardID == card.id ? .soft : nil), in: .rect(cornerRadius: Radius.control))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { CardMenu(store: store, project: project, card: card) }
    }
}

// MARK: Charts

/// The work left in one sprint, day by day, against a line for getting the same done every day.
private struct BurndownPanel: View {
    var report: SprintReport
    var sprint: SprintReport.Sprint
    var burndown: Burndown

    var body: some View {
        let unit = report.unit == .points ? "points" : "cards"
        Panel(title: "Work left", detail: burndown.scope > 0 ? "\(burndown.scope.short) \(unit) in all" : nil) {
            ChartFrame { chart }
                .overlay {
                    if let empty {
                        Text(empty).font(.callout).foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.vertical, 6).background(Color.surface, in: .capsule)
                    }
                }
            HStack(spacing: Space.page) {
                ChartKey(name: "Left")
                ChartKey(name: "Even pace", isDashed: true)
            }
            let missing = report.unestimated(in: sprint)
            if missing > 0 {
                Text("\(missing) card\(missing == 1 ? " has" : "s have") no estimate, so \(missing == 1 ? "it counts" : "they count") for nothing here.")
                    .font(.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Said in place of a line when there's none to draw.
    private var empty: String? {
        if burndown.scope == 0 { return "Nothing is planned for this sprint" }
        return report.isUpcoming(sprint) ? "Starts \(sprint.iteration.start.formatted())" : nil
    }

    private var chart: some View {
        let days = max(burndown.days, 1)
        let top = max(burndown.scope, burndown.points.map(\.left).max() ?? 0, 1)
        return Chart {
            ForEach([0, days], id: \.self) { index in
                LineMark(x: .value("Day", index), y: .value("Even pace", burndown.guide(at: index)), series: .value("Line", "Even pace"))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            ForEach(burndown.points) { point in
                AreaMark(x: .value("Day", point.index), y: .value("Left", point.left))
                    .foregroundStyle(.tint.opacity(0.12))
                LineMark(x: .value("Day", point.index), y: .value("Left", point.left), series: .value("Line", "Left"))
                    .foregroundStyle(.tint)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            if let last = burndown.points.last {
                PointMark(x: .value("Day", last.index), y: .value("Left", last.left)).foregroundStyle(.tint)
            }
        }
        .chartXScale(domain: 0...days)
        .chartYScale(domain: 0...top)
        .chartXAxis {
            // About a label a week's worth of days apart at most, so they fit on a phone.
            AxisMarks(values: Array(stride(from: 0, through: days, by: max(1, (days + 6) / 7)))) { value in
                AxisGridLine()
                AxisValueLabel {
                    // Never with the year, which the heading's dates already make clear. Made into words here,
                    // because a date handed to Text is shown in the device's time zone, a day early west of Greenwich.
                    if let index = value.as(Int.self) {
                        Text(sprint.iteration.start.adding(days: index).utcDate.formatted(Date.FormatStyle(timeZone: .gmt).month(.abbreviated).day()))
                    }
                }
            }
        }
        .accessibilityLabel("Work left in \(sprint.iteration.title), day by day")
    }
}

/// What each sprint got done and what it left, with the usual amount as a line. Choosing a bar shows that sprint.
private struct PacePanel: View {
    var report: SprintReport
    var selected: String
    var choose: (String) -> Void

    /// More than this and the names under the bars no longer fit.
    private static let most = 8

    var body: some View {
        let sprints = Array(report.started.suffix(Self.most))
        Panel(title: "Done each sprint", detail: report.usual.map { "Usually \($0.short)" }) {
            ChartFrame {
                Chart {
                    ForEach(sprints) { sprint in
                        BarMark(x: .value("Sprint", sprint.id), y: .value("Done", report.done(sprint)))
                            .foregroundStyle(.tint.opacity(sprint.id == selected ? 1 : 0.5))
                        BarMark(x: .value("Sprint", sprint.id), y: .value("Left", report.left(sprint)))
                            .foregroundStyle(Color.secondary.opacity(sprint.id == selected ? 0.4 : 0.22))
                    }
                    if let usual = report.usual {
                        RuleMark(y: .value("Usually done", usual))
                            .foregroundStyle(Color.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
                }
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel {
                            if let id = value.as(String.self), let sprint = sprints.first(where: { $0.id == id }) {
                                Text(sprint.iteration.title).fontWeight(id == selected ? .semibold : .regular)
                            }
                        }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(.rect)
                            .onTapGesture { location in
                                guard let frame = proxy.plotFrame else { return }
                                if let id: String = proxy.value(atX: location.x - geometry[frame].origin.x) { choose(id) }
                            }
                    }
                }
            }
            .accessibilityLabel("What each sprint got done")
            HStack(spacing: Space.page) {
                ChartKey(name: "Done")
                ChartKey(name: "Left open", isFaint: true)
                if report.usual != nil { ChartKey(name: "Usual", isDashed: true) }
            }
        }
    }
}

/// Draws a chart anew whenever its panel gets another width. Left to itself, or even with a new frame,
/// a chart keeps the width it had before a card opened beside it, and then stops short or spills over.
private struct ChartFrame<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in content.id(proxy.size.width) }
            .frame(height: 220)
    }
}

/// Says what a color or a line in a chart stands for.
private struct ChartKey: View {
    var name: String
    var isDashed = false
    var isFaint = false

    var body: some View {
        HStack(spacing: 6) {
            if isDashed {
                HStack(spacing: 2) { ForEach(0..<3, id: \.self) { _ in Capsule().fill(Color.secondary).frame(width: 4, height: 2) } }
            } else {
                Capsule().fill(isFaint ? AnyShapeStyle(Color.secondary.opacity(0.3)) : AnyShapeStyle(.tint)).frame(width: 12, height: 6)
            }
            Text(name)
        }
        .font(.small)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}

// MARK: Pieces

private struct Fact: Identifiable {
    var title: String
    var value: String
    var caption: String
    var progress: Double?

    var id: String { title }
}

private struct FactTile: View {
    var fact: Fact

    var body: some View {
        VStack(alignment: .leading, spacing: Space.tight) {
            Text(fact.title).font(.callout).foregroundStyle(.secondary)
            Text(fact.value).font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(fact.caption).font(.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let progress = fact.progress { ProgressBar(value: progress).padding(.top, Space.tight) }
        }
        .padding(Space.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surface()
        .accessibilityElement(children: .combine)
    }
}

private struct Panel<Content: View>: View {
    var title: String
    var detail: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.card) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let detail { Text(detail).font(.callout).foregroundStyle(.secondary).monospacedDigit() }
            }
            content
        }
        .padding(Space.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }
}

private extension View {
    /// The same plate a card sits on.
    func surface() -> some View {
        background(Color.surface, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(.separator.opacity(0.7), lineWidth: 1) }
    }
}

#if DEBUG
private struct InsightsPreview: View {
    @State private var store = BoardStore(projectID: "demo", service: DemoService(), viewer: DemoService.viewer)

    var body: some View {
        ZStack {
            Color.page.ignoresSafeArea()
            if let project = store.project { InsightsLayout(store: store, project: project, cards: store.cards) }
        }
        .task { await store.refresh() }
    }
}

#Preview("Insights", traits: .fixedLayout(width: 1180, height: 820)) { InsightsPreview() }
#Preview("Insights, narrow", traits: .fixedLayout(width: 390, height: 820)) { InsightsPreview() }
#endif
