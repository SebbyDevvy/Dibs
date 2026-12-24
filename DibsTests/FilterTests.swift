import Foundation
import Testing
@testable import Dibs

/// Two weeks into the demo project's third sprint is "today".
let testDay = CalendarDay(year: 2026, month: 3, day: 12)
let demo = Demo.snapshot(today: testDay)

func cards(_ filter: String, viewer: String? = "robin") -> [Int] {
    let query = FilterQuery(filter)
    let context = FilterQuery.Context(project: demo.project, today: testDay, viewer: viewer)
    return demo.cards.filter { query.matches($0, context) }.compactMap(\.number).sorted()
}

struct FilterTests {
    @Test func emptyFilterShowsEverything() { #expect(cards("").count == demo.cards.count) }

    @Test func words() {
        #expect(cards("map tiles") == [111])
        #expect(cards("\"share a trip\"") == [102])
        #expect(cards("#118") == [118])
    }

    @Test func fieldsMatchByNameIgnoringCase() {
        #expect(cards("status:done") == [110, 111, 112, 113])
        #expect(cards("status:\"In review\"") == [114, 118])
        #expect(cards("status:Done,\"In review\"") == [110, 111, 112, 113, 114, 118])
    }

    @Test func negation() {
        #expect(cards("status:Done -label:maps") == [112, 113])
        #expect(cards("type:Bug -status:Done") == [117, 124, 125])
    }

    @Test func orAndBrackets() {
        #expect(cards("status:Done OR status:\"In review\"") == [110, 111, 112, 113, 114, 118])
        #expect(cards("type:Bug (status:Done or status:Ready)") == [113, 125])
        #expect(cards("status:Ready AND type:Feature") == [102])
    }

    @Test func iterations() {
        #expect(cards("sprint:@current") == [113, 114, 115, 116, 117, 118])
        #expect(cards("sprint:@next") == [119, 120, 125])
        #expect(cards("sprint:>@current") == [119, 120, 121, 122, 125])
        #expect(cards("sprint:@previous") == [111, 112])
        #expect(cards("sprint:\"Sprint 1\"") == [110])
        #expect(cards("no:sprint type:Bug") == [124])
    }

    @Test func numbersAndDates() {
        #expect(cards("estimate:>=8") == [111, 121])
        #expect(cards("estimate:1..2 is:open") == [117, 124, 125])
        #expect(cards("start-date:<@today") == [101, 102])
        #expect(cards("target-date:>@today+2w") == [102])
    }

    @Test func peopleAndParents() {
        #expect(cards("assignee:@me") == cards("assignee:robin"))
        #expect(cards("no:assignee has:sprint") == [120, 121, 122])
        #expect(cards("parent-issue:#103") == [122, 123])
        #expect(cards("label:good*") == [122, 124])
    }

    @Test func halfTypedAndBrokenFilters() {
        #expect(cards("status:").count == demo.cards.count)
        #expect(cards("status:Done)") == [110, 111, 112, 113])
        #expect(cards("(status:Done") == [110, 111, 112, 113])
        #expect(cards("colour:red").isEmpty)
    }

    @Test func facetsWriteTheSameLanguage() {
        var facets = Facets()
        facets.selected = ["status": ["Done", "In review"], "label": [Facets.none]]
        #expect(facets.filter == "no:label status:Done,\"In review\"")
        facets.selected = ["label": ["maps", Facets.none], "status": ["Done"]]
        #expect(cards(facets.filter) == [110, 111])
        facets.selected["label"] = ["good first issue", Facets.none]
        facets.selected["status"] = nil
        #expect(cards(facets.filter).contains(122))
        #expect(!cards(facets.filter).contains(110))
    }
}

struct GroupingTests {
    @Test func arrowKeysMoveBetweenCards() {
        func group(_ id: String, _ cards: String...) -> CardGroup {
            CardGroup(id: id, title: id, value: .fixed, cards: cards.map { Card(id: $0, kind: .draft, title: $0) })
        }
        let groups = [group("A", "1", "2", "3"), group("empty"), group("B", "4", "1")]
        func move(_ group: String, _ card: String, _ direction: CardCursor.Direction, board: Bool = true) -> [String?] {
            let found = CardCursor.move(.init(groupID: group, cardID: card), direction, in: groups, sideBySide: board)
            return [found?.groupID, found?.cardID]
        }
        #expect(CardCursor.move(nil, .down, in: groups, sideBySide: true) == .init(groupID: "A", cardID: "1"))
        #expect(CardCursor.move(nil, .down, in: [], sideBySide: true) == nil)
        #expect(move("A", "1", .down) == ["A", "2"] && move("A", "1", .up) == ["A", "1"] && move("A", "3", .down) == ["A", "3"])
        // Past the empty column, to the nearest row there.
        #expect(move("A", "3", .right) == ["B", "1"] && move("B", "4", .left) == ["A", "1"] && move("B", "4", .right) == ["B", "4"])
        // The same card in two groups.
        #expect(move("B", "1", .up) == ["B", "4"])
        // It went to another column.
        #expect(move("B", "2", .down) == ["A", "3"])
        #expect(move("A", "3", .down, board: false) == ["B", "4"] && move("B", "4", .up, board: false) == ["A", "3"])
    }

    private func groups(_ field: String, keepsEmpty: Bool = false) -> [CardGroup] {
        Grouping.groups(demo.cards, by: demo.project.field(named: field), today: testDay, keepsEmpty: keepsEmpty)
    }

    @Test func columnsFollowTheProjectsOrder() {
        #expect(groups("Status").map(\.title) == Demo.statuses.map(\.name))
    }

    @Test func sprintColumnsLeaveOutFinishedOnes() {
        #expect(groups("Sprint", keepsEmpty: true).map(\.title) == ["No sprint", "Sprint 3", "Sprint 4", "Sprint 5", "Sprint 6"])
    }

    @Test func everyCardLandsSomewhere() {
        for field in demo.project.fields where field.canGroup {
            let found = Set(Grouping.groups(demo.cards, by: field, today: testDay, keepsEmpty: false).flatMap { $0.cards.map(\.id) })
            #expect(found.count == demo.cards.count, "\(field.name)")
        }
    }

    @Test func sortingPutsMissingValuesLastBothWays() {
        for ascending in [true, false] {
            let sorted = Grouping.sort(demo.cards, by: [.init(fieldID: "estimate", ascending: ascending)], in: demo.project)
            #expect(sorted.suffix(3).allSatisfy { $0.values["estimate"] == nil })
            #expect(sorted.first?.number(in: demo.project.estimateField) == (ascending ? 1 : 8))
        }
    }
}

struct RoadmapTests {
    private var plan: RoadmapPlan {
        RoadmapPlan(demo.cards, project: demo.project, groupedBy: demo.project.field(named: "Parent issue"), today: testDay)
    }

    @Test func barsInOneLaneNeverOverlap() {
        for row in plan.rows {
            for lane in Dictionary(grouping: row.bars, by: \.lane).values {
                let sorted = lane.sorted { $0.start < $1.start }
                #expect(zip(sorted, sorted.dropFirst()).allSatisfy { $0.end <= $1.start })
            }
        }
    }

    @Test func unplannedCardsAreListed() {
        // 103 is the feature 123 and 124 belong to, so planning those plans it.
        #expect(plan.unscheduled.compactMap(\.number) == [123, 124])
        #expect(plan.rows.flatMap(\.bars).count + 3 == demo.cards.count)
    }

    @Test func totalsCountHiddenAndFinishedCards() throws {
        let field = demo.project.field(named: "Parent issue")
        let open = RoadmapPlan(demo.cards.filter(\.isOpen), all: demo.cards, project: demo.project, groupedBy: field, today: testDay)
        for row in open.rows {
            let cards = demo.cards.filter { ($0.parent?.id ?? CardGroup.none) == row.id && $0.kind != .pullRequest }
            let summary = try #require(row.summary)
            #expect((summary.cards, summary.cardsDone) == (cards.count, cards.count { !$0.isOpen }))
            #expect(row.bars.allSatisfy { summary.start <= $0.start && $0.end <= summary.end })
            #expect(open.start <= summary.start)
        }
        // A status already says how far its cards are.
        #expect(!RoadmapPlan.summarizes(demo.project.statusField, in: demo.project))
        #expect(!RoadmapPlan.summarizes(demo.project.iterationField, in: demo.project))
    }

    @Test func movingACardPicksTheSprintThere() throws {
        let card = try #require(demo.cards.first { $0.number == 124 })
        #expect(RoadmapPlan.edits(moving: card, to: testDay, in: demo.project) == [.field("sprint", .iteration("i2"))])
    }

    @Test func movingByDatesKeepsTheLength() throws {
        var project = demo.project
        project.fields.removeAll { $0.id == "sprint" }
        let card = try #require(demo.cards.first { $0.number == 101 })
        let edits = RoadmapPlan.edits(moving: card, to: testDay, in: project)
        #expect(edits == [.field("start", .date(testDay)), .field("target", .date(testDay.adding(days: 41)))])
    }

    @Test func sprintSummaryAddsUpPoints() {
        let summary = SprintSummary(demo.cards.filter { $0.values["sprint"] == .iteration("i2") }, estimate: demo.project.estimateField)
        #expect((summary.cards, summary.cardsDone, summary.points, summary.pointsDone) == (6, 1, 20, 2))
    }

    @Test func daysCrossMonthsYearsAndClockChanges() {
        #expect(CalendarDay("2026-12-31")?.adding(days: 1).text == "2027-01-01")
        #expect(CalendarDay("2028-03-01")!.days(since: CalendarDay("2028-02-28")!) == 2)
        #expect(CalendarDay("2026-04-10")!.days(since: CalendarDay("2026-03-01")!) == 40)
    }
}
