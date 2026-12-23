import Foundation

/// Where everything goes on the roadmap, in days, so drawing it only has to multiply.
nonisolated struct RoadmapPlan: Equatable, Sendable {
    struct Bar: Equatable, Identifiable, Sendable {
        var card: Card
        var start: CalendarDay
        /// The first day after the bar.
        var end: CalendarDay
        var lane: Int
        var id: String { card.id }
        var days: Int { end.days(since: start) }
    }

    struct Row: Equatable, Identifiable, Sendable {
        var group: CardGroup
        var bars: [Bar]
        var lanes: Int
        var id: String { group.id }
    }

    var start: CalendarDay
    var end: CalendarDay
    var rows: [Row]
    /// Open cards without a sprint or dates.
    var unscheduled: [Card]

    var days: Int { end.days(since: start) }

    /// A card spans its iteration, or its own dates when it has none.
    static func span(of card: Card, in project: Project) -> (start: CalendarDay, end: CalendarDay)? {
        if let iteration = card.iteration(in: project.iterationField) { return (iteration.start, iteration.end) }
        let fields = project.roadmapDates
        let (first, last) = (card.date(in: fields.start), card.date(in: fields.end))
        guard let start = first ?? last, let end = last ?? first else { return nil }
        return (min(start, end), max(start, end).adding(days: 1))
    }

    /// - Parameter labelDays: How many days' width a title needs, so a short bar's title doesn't run into the next bar.
    init(_ cards: [Card], project: Project, groupedBy field: Field?, today: CalendarDay, labelDays: Int = 0) {
        var spans: [String: (start: CalendarDay, end: CalendarDay)] = [:]
        for card in cards { spans[card.id] = Self.span(of: card, in: project) }

        rows = Grouping.groups(cards.filter { spans[$0.id] != nil }, by: field, today: today, keepsEmpty: false).map { group in
            var laneEnds: [CalendarDay] = []
            // Sorted by start, each bar goes in the first lane that's free again.
            let sorted = group.cards.enumerated().sorted {
                let (a, b) = (spans[$0.element.id]!.start, spans[$1.element.id]!.start)
                return a == b ? $0.offset < $1.offset : a < b
            }
            let bars = sorted.map { _, card -> Bar in
                let span = spans[card.id]!
                let lane = laneEnds.firstIndex { $0 <= span.start } ?? laneEnds.count
                let end = max(span.end, span.start.adding(days: labelDays))
                if lane == laneEnds.count { laneEnds.append(end) } else { laneEnds[lane] = end }
                return Bar(card: card, start: span.start, end: span.end, lane: lane)
            }
            return Row(group: group, bars: bars, lanes: laneEnds.count)
        }
        unscheduled = cards.filter { spans[$0.id] == nil && $0.isOpen && $0.kind != .pullRequest }

        // Always show the present and every sprint still to come, so there's somewhere to plan into.
        let coming = project.iterationField?.iterations.filter { $0.end > today } ?? []
        let starts = spans.values.map(\.start) + coming.map(\.start) + [today.adding(days: -7)]
        let ends = spans.values.map(\.end) + coming.map(\.end) + [today.adding(days: 42)]
        // One card with a mistyped year shouldn't stretch the page for miles.
        start = max(starts.min() ?? today, today.adding(days: -365)).adding(days: -2)
        end = min(ends.max() ?? today, today.adding(days: 730)).adding(days: 2)
    }

    func offset(of day: CalendarDay) -> Int { day.days(since: start) }

    /// The first day of each month on show.
    var months: [CalendarDay] {
        var month = CalendarDay(year: start.year, month: start.month, day: 1)
        var months: [CalendarDay] = []
        while month < end {
            months.append(month)
            month = month.month == 12 ? CalendarDay(year: month.year + 1, month: 1, day: 1) : CalendarDay(year: month.year, month: month.month + 1, day: 1)
        }
        return months
    }

    /// The changes that put a card on `day`: into the sprint there, or its dates moved with their length kept.
    static func edits(moving card: Card, to day: CalendarDay, in project: Project) -> [Edit] {
        if let field = project.iterationField, let iteration = field.iterations.first(where: { $0.contains(day) }) {
            return [.field(field.id, .iteration(iteration.id))]
        }
        let fields = project.roadmapDates
        // Moving by dates only shows when no sprint is deciding the place.
        guard card.iteration(in: project.iterationField) == nil, let endField = fields.end ?? fields.start else { return [] }
        let length = span(of: card, in: project).map { $0.end.days(since: $0.start) } ?? 7
        var edits: [Edit] = [.field(endField.id, .date(fields.start == nil || fields.end == nil ? day : day.adding(days: length - 1)))]
        if let startField = fields.start, startField.id != endField.id { edits.insert(.field(startField.id, .date(day)), at: 0) }
        return edits
    }
}
