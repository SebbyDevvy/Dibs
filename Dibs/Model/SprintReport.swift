import Foundation

/// How a project's iterations went and how the current one is going.
/// GitHub keeps no history of a project, so every number comes from the cards as they are now:
/// a card counts for the iteration it's in today, and one moved on to a later iteration leaves no trace in the earlier.
nonisolated struct SprintReport: Equatable, Sendable {
    enum Unit: Sendable { case points, cards }

    struct Sprint: Equatable, Identifiable, Sendable {
        var iteration: Iteration
        var summary: SprintSummary
        /// Its issues and drafts, in the project's order. Pull requests don't count, as in `SprintSummary`.
        var cards: [Card]

        var id: String { iteration.id }
    }

    /// Every iteration, oldest first.
    var sprints: [Sprint] = []
    /// Points once any card in an iteration has an estimate, and the number of cards until then.
    var unit = Unit.cards
    var estimate: Field?
    var today: CalendarDay

    /// How many finished iterations the usual pace looks back over.
    static let usualSpan = 3

    init(cards: [Card], project: Project, today: CalendarDay) {
        self.today = today
        guard let field = project.iterationField else { return }
        estimate = project.estimateField
        let sorted = Dictionary(grouping: cards.filter { $0.kind != .pullRequest }) { $0.iteration(in: field)?.id }
        sprints = field.iterations.map { iteration in
            let cards = sorted[iteration.id] ?? []
            return Sprint(iteration: iteration, summary: SprintSummary(cards, estimate: estimate), cards: cards)
        }
        if sprints.contains(where: { $0.summary.points > 0 }) { unit = .points }
    }

    // MARK: Which sprint

    var current: Sprint? { sprints.last { $0.iteration.contains(today) } }
    var finished: [Sprint] { sprints.filter { $0.iteration.end <= today } }
    /// Finished or under way.
    var started: [Sprint] { sprints.filter { $0.iteration.start <= today } }
    /// The one to show first: the current one, or else the latest that ended, or else the next.
    var featured: Sprint? { current ?? finished.last ?? sprints.first }

    func isFinished(_ sprint: Sprint) -> Bool { sprint.iteration.end <= today }
    func isUpcoming(_ sprint: Sprint) -> Bool { sprint.iteration.start > today }

    // MARK: Amounts

    func size(_ card: Card) -> Double { unit == .points ? card.number(in: estimate) ?? 0 : 1 }
    func total(_ sprint: Sprint) -> Double { unit == .points ? sprint.summary.points : Double(sprint.summary.cards) }
    func done(_ sprint: Sprint) -> Double { unit == .points ? sprint.summary.pointsDone : Double(sprint.summary.cardsDone) }
    func left(_ sprint: Sprint) -> Double { total(sprint) - done(sprint) }

    /// Cards that add nothing to the points, because nobody estimated them.
    func unestimated(in sprint: Sprint) -> Int {
        unit == .points ? sprint.cards.count { ($0.number(in: estimate) ?? 0) == 0 } : 0
    }

    /// What a sprint usually gets done: the average of the last few finished ones that had any work in them.
    var usual: Double? {
        let recent = finished.filter { total($0) > 0 }.suffix(Self.usualSpan)
        return recent.isEmpty ? nil : recent.reduce(0) { $0 + done($1) } / Double(recent.count)
    }

    func burndown(of sprint: Sprint, timeZone: TimeZone = .current) -> Burndown {
        Burndown(sprint.cards, in: sprint.iteration, today: today, timeZone: timeZone, size: size)
    }
}

/// The work left in an iteration at the end of each day, rebuilt from when its cards were made and closed.
nonisolated struct Burndown: Equatable, Sendable {
    struct Point: Equatable, Identifiable, Sendable {
        /// 0 is the morning the iteration starts, and 1 the end of its first day.
        var index: Int
        var left: Double

        var id: Int { index }
    }

    /// Everything in the iteration that wasn't already closed when it began.
    var scope = 0.0
    /// How many days the iteration lasts.
    var days: Int
    /// One for each day so far. Empty until the iteration starts.
    var points: [Point] = []

    init(_ cards: [Card], in iteration: Iteration, today: CalendarDay, timeZone: TimeZone = .current, size: (Card) -> Double) {
        days = iteration.days
        func index(_ date: Date?) -> Int? { date.map { CalendarDay($0, timeZone: timeZone).days(since: iteration.start) } }

        // When each card joins and leaves the work that's left, as an index like `Point.index`.
        var spans: [(size: Double, from: Int, to: Int?)] = []
        for card in cards {
            // Sprints are often planned on their first day, so a card made then was there from the start.
            let made = index(card.created).map { $0 > 0 ? $0 + 1 : 0 } ?? 0
            // Without a date there's no telling when it closed, so it's left out instead of guessed at.
            let closed = card.isOpen ? nil : index(card.closed).map { max($0 + 1, 0) } ?? 0
            guard closed != 0 else { continue }
            scope += size(card)
            spans.append((size(card), made, closed))
        }

        let last = min(days, today.days(since: iteration.start) + 1)
        guard last >= 0, today >= iteration.start else { return }
        points = (0...last).map { index in
            Point(index: index, left: spans.reduce(0) { sum, span in
                span.from <= index && (span.to ?? .max) > index ? sum + span.size : sum
            })
        }
    }

    /// What would be left at `index` if the same amount got done every day.
    func guide(at index: Int) -> Double {
        days > 0 ? scope * (1 - Double(min(max(index, 0), days)) / Double(days)) : 0
    }

    var left: Double? { points.last?.left }

    /// How far the latest day is above the guide. Negative when the work is ahead of it.
    var gap: Double? { points.last.map { $0.left - guide(at: $0.index) } }
}
