import Foundation
import Testing
@testable import Dibs

/// Six one-week sprints from March 1. "Today" is April 8, the fourth day of the sixth.
struct SprintReportTests {
    private let today = CalendarDay(year: 2026, month: 4, day: 8)

    private var project: Project {
        let first = CalendarDay(year: 2026, month: 3, day: 1)
        let sprints = (0..<6).map { Iteration(id: "s\($0 + 1)", title: "Sprint \($0 + 1)", start: first.adding(days: $0 * 7), days: 7) }
        return Project(
            id: "p", title: "Project", owner: "owner", number: 1, url: Demo.url, canEdit: true,
            fields: [Field(id: "sprint", name: "Cycle", kind: .iteration(sprints)), Field(id: "size", name: "Size", kind: .number)], views: []
        )
    }

    private func noon(_ month: Int, _ day: Int) -> Date {
        CalendarDay(year: 2026, month: month, day: day).utcDate.addingTimeInterval(43_200)
    }

    private func card(
        _ id: String, sprint: Int?, points: Double? = nil, made: Date? = nil, closed: Date? = nil, isOpen: Bool? = nil, kind: Card.Kind = .issue
    ) -> Card {
        var values: [String: FieldValue] = [:]
        if let sprint { values["sprint"] = .iteration("s\(sprint)") }
        if let points { values["size"] = .number(points) }
        let isOpen = isOpen ?? (closed == nil)
        return Card(id: id, kind: kind, title: id, state: isOpen ? .open : .completed, created: made ?? noon(2, 1), closed: closed, values: values)
    }

    private func report(_ cards: [Card], today: CalendarDay? = nil) -> SprintReport {
        SprintReport(cards: cards, project: project, today: today ?? self.today)
    }

    /// The sixth sprint, with a bit of everything that can happen to a card.
    private var current: [Card] {
        [
            card("stays", sprint: 6, points: 5),
            card("closes", sprint: 6, points: 3, closed: noon(4, 6)),
            card("added", sprint: 6, points: 2, made: noon(4, 7)),
            card("closed before", sprint: 6, points: 1, closed: noon(4, 1)),
            card("planned and closed on day one", sprint: 6, points: 4, made: noon(4, 5), closed: noon(4, 5)),
            card("pull request", sprint: 6, points: 8, kind: .pullRequest),
        ]
    }

    @Test func countsPointsOnceAnythingIsEstimated() throws {
        let plain = report([card("a", sprint: 6), card("b", sprint: 6, closed: noon(4, 6))])
        let sprint = try #require(plain.current)
        #expect(plain.unit == .cards)
        #expect((plain.total(sprint), plain.done(sprint), plain.left(sprint)) == (2, 1, 1))
        #expect(plain.unestimated(in: sprint) == 0)

        let sized = report([card("a", sprint: 6, points: 5), card("b", sprint: 6, closed: noon(4, 6)), card("c", sprint: 2, points: 3)])
        let now = try #require(sized.current)
        #expect(sized.unit == .points)
        #expect((sized.total(now), sized.done(now)) == (5, 0))
        #expect(sized.unestimated(in: now) == 1)
    }

    @Test func pullRequestsDoNotCount() throws {
        let report = report(current)
        let sprint = try #require(report.current)
        #expect(sprint.cards.count == 5)
        #expect((report.total(sprint), report.done(sprint)) == (15, 8))
    }

    @Test func theUsualPaceAveragesTheLastFinishedSprintsWithWork() {
        // The fourth sprint was empty, a holiday perhaps, and the first is too long ago to count.
        let cards = [
            card("old", sprint: 1, points: 20, closed: noon(3, 5)),
            card("a", sprint: 2, points: 4, closed: noon(3, 10)),
            card("b", sprint: 3, points: 6, closed: noon(3, 18)),
            card("c", sprint: 5, points: 8, closed: noon(4, 2)), card("left behind", sprint: 5, points: 2),
            card("now", sprint: 6, points: 30, closed: noon(4, 6)),
        ]
        #expect(report(cards).usual == 6)
        #expect(report([card("now", sprint: 6, points: 3)]).usual == nil)
    }

    @Test func showsTheCurrentSprintFirst() {
        let cards = [card("a", sprint: 2, points: 1)]
        #expect(report(cards).featured?.id == "s6")
        #expect(report(cards, today: CalendarDay(year: 2026, month: 6, day: 1)).featured?.id == "s6")
        #expect(report(cards, today: CalendarDay(year: 2026, month: 1, day: 1)).featured?.id == "s1")
        #expect(report(cards).started.count == 6 && report(cards).finished.count == 5)
    }

    @Test func burndownFollowsWhenCardsWereMadeAndClosed() throws {
        let report = report(current)
        let burndown = report.burndown(of: try #require(report.current), timeZone: .gmt)
        // What closed before the sprint began was never work for it.
        #expect(burndown.scope == 14)
        #expect(burndown.points.map(\.left) == [12, 8, 5, 7, 7])
        #expect(burndown.left == report.left(try #require(report.current)))
        #expect(burndown.guide(at: 0) == 14 && burndown.guide(at: 7) == 0)
        #expect(try #require(burndown.gap) == 1)
    }

    @Test func aFinishedSprintShowsEveryDayAndWhatWasLeft() throws {
        let report = report([
            card("done", sprint: 5, points: 8, closed: noon(4, 2)), card("left behind", sprint: 5, points: 2),
            card("closed late", sprint: 5, points: 1, closed: noon(4, 7)),
        ])
        let burndown = report.burndown(of: try #require(report.sprints.first { $0.id == "s5" }), timeZone: .gmt)
        #expect(burndown.points.count == 8)
        #expect(burndown.points.map(\.left) == [11, 11, 11, 11, 11, 3, 3, 3])
    }

    @Test func aSprintThatHasNotStartedHasNoLine() throws {
        let report = report([card("a", sprint: 6, points: 3)], today: CalendarDay(year: 2026, month: 3, day: 30))
        let sprint = try #require(report.sprints.last)
        #expect(report.isUpcoming(sprint))
        let burndown = report.burndown(of: sprint, timeZone: .gmt)
        #expect(burndown.points.isEmpty && burndown.scope == 3 && burndown.gap == nil)
    }

    @Test func aClosedCardWithoutADateIsLeftOut() throws {
        let report = report([card("a", sprint: 6, points: 3), card("no date", sprint: 6, points: 5, isOpen: false)])
        let burndown = report.burndown(of: try #require(report.current), timeZone: .gmt)
        #expect(burndown.scope == 3)
        #expect(burndown.points.allSatisfy { $0.left == 3 })
    }

    @Test func aProjectWithoutSprintsHasNothingToReport() {
        var project = project
        project.fields.removeAll { $0.id == "sprint" }
        let report = SprintReport(cards: [card("a", sprint: nil)], project: project, today: today)
        #expect(report.sprints.isEmpty && report.featured == nil && report.usual == nil)
    }

    @Test func insightsAreOfferedOnlyWithSprints() {
        // Last, so ⌘1 to ⌘3 still open the views they did.
        #expect(demo.project.builtInViews.map(\.id) == ["builtin.board", "builtin.sprints", "builtin.roadmap", "builtin.insights"])
        var plain = project
        plain.fields.removeAll { $0.id == "sprint" }
        #expect(!plain.builtInViews.contains { $0.layout == .insights })
        // GitHub can't save it, so no view is offered it as a layout.
        #expect(!SavedView.Layout.allCases.contains(.insights))
    }

    @Test func theDemoChartsEndWhereTheirSummariesDo() throws {
        let report = SprintReport(cards: demo.cards, project: demo.project, today: testDay)
        #expect(report.unit == .points)
        #expect(report.current?.iteration.title == "Sprint 3")
        #expect(try #require(report.usual) > 0)
        for sprint in report.started {
            let burndown = report.burndown(of: sprint)
            #expect(burndown.left == report.left(sprint), "\(sprint.iteration.title)")
            // Something happens during the sprint, so the demo has a line worth looking at.
            #expect(burndown.scope > 0 && Set(burndown.points.map(\.left)).count > 1, "\(sprint.iteration.title)")
        }
    }
}
