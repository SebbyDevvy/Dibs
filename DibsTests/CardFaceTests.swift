import Foundation
import Testing
@testable import Dibs

struct CardFaceTests {
    let project = Demo.project(today: CalendarDay(.now))

    private func face(_ view: SavedView, cards: [Card] = []) -> CardFace {
        CardFace(project: project, view: view, columns: project.field(view.columnFieldID), cards: cards)
    }

    @Test func aStatusBoardLeavesOutTheStatus() throws {
        let face = face(try #require(project.builtInViews.first { $0.id == "builtin.board" }))
        #expect(face.options.isEmpty)
        #expect(face.priority?.id == "priority")
        #expect(face.iteration?.id == "sprint")
        #expect(face.estimate?.id == "estimate")
        #expect(face.showsLabels && face.showsAssignees && face.showsType)
    }

    @Test func aSprintBoardShowsTheStatusInsteadOfTheSprint() throws {
        let face = face(try #require(project.builtInViews.first { $0.id == "builtin.sprints" }))
        #expect(face.options.map(\.id) == ["status"])
        #expect(face.iteration == nil)
    }

    @Test func aViewWithChosenFieldsShowsOnlyThose() {
        let view = SavedView(id: "v", name: "Lean", layout: .board, columnFieldID: "status", visibleFieldIDs: ["title", "status", "assignees", "sprint"])
        let face = face(view)
        #expect(face.showsAssignees)
        #expect(face.iteration?.id == "sprint")
        #expect(face.priority == nil)
        #expect(face.estimate == nil)
        #expect(face.options.isEmpty)
        #expect(!face.showsLabels && !face.showsType && !face.showsParent && !face.showsSubIssues)
    }

    @Test func theRepositoryShowsOnlyWhenThereAreSeveral() throws {
        let board = try #require(project.builtInViews.first)
        let one = Card(id: "a", kind: .issue, title: "One", repository: "demo/trailhead")
        let other = Card(id: "b", kind: .issue, title: "Other", repository: "demo/website")
        #expect(!face(board, cards: [one, one]).showsRepository)
        #expect(face(board, cards: [one, other]).showsRepository)
    }
}
