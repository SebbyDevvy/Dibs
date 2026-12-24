import Foundation
import Testing
@testable import Dibs

@MainActor struct StoreTests {
    let service = DemoService(today: CalendarDay(.now))

    private func store() async -> BoardStore {
        let store = BoardStore(projectID: "demo", service: service, viewer: DemoService.viewer)
        await store.refresh()
        return store
    }

    private func number(_ number: Int, in store: BoardStore) throws -> Card { try #require(store.cards.first { $0.number == number }) }

    @Test func editsShowAtOnceAndReachTheServer() async throws {
        let store = await store()
        store.apply(.field("status", .option("s5")), to: "card115")
        #expect(try number(115, in: store).values["status"] == .option("s5"))
        await store.waitForSaves()
        await store.refresh(everything: true)
        #expect(try number(115, in: store).values["status"] == .option("s5"))
        #expect(store.notice == nil)
    }

    @Test func aRefusedEditGoesBack() async throws {
        let store = await store()
        let before = try number(115, in: store)
        await service.failNextChange(GitHubError.api("no"))
        store.apply(.field("status", .option("s5")), to: "card115")
        await store.waitForSaves()
        #expect(try number(115, in: store) == before)
        #expect(store.notice?.tone == .problem)
    }

    @Test func aRefusedEditDoesNotUndoANewerOne() async throws {
        let store = await store()
        await service.failNextChange(GitHubError.api("no"))
        store.apply(.title("First"), to: "card115")
        store.apply(.title("Second"), to: "card115")
        await store.waitForSaves()
        #expect(try number(115, in: store).title == "Second")
    }

    @Test func refreshingWaitsWhenTheLimitIsUsedUp() async throws {
        let store = await store()
        #expect(store.refreshDelay == BoardStore.usualDelay)
        await service.failNextLoad(GitHubError.rateLimited(until: Date.now.addingTimeInterval(1800)))
        await store.refresh(everything: true)
        #expect(store.refreshDelay > .seconds(1700) && store.refreshDelay <= .seconds(1800))
        #expect(!store.cards.isEmpty)
        await store.refresh(everything: true)
        #expect(store.refreshDelay == BoardStore.usualDelay)
    }

    @Test func aRefreshKeepsUnsavedEdits() async throws {
        let store = await store()
        store.apply(.title("Mine"), to: "card115")
        await store.refresh(everything: true)
        #expect(try number(115, in: store).title == "Mine")
    }

    @Test func droppingMovesBetweenColumnsAndAboveACard() async throws {
        let store = await store()
        let groups = Grouping.groups(store.cards, by: store.columnField, today: store.today, keepsEmpty: true)
        let review = try #require(groups.first { $0.title == "In review" })
        store.drop("card125", in: review, by: store.columnField, before: "card118")
        await store.waitForSaves()
        await store.refresh(everything: true)
        let order = store.cards.filter { $0.values["status"] == .option("s4") }.compactMap(\.number)
        #expect(order == [114, 125, 118])
    }

    @Test func changesNotAllowedAreIgnored() async throws {
        let store = await store()
        store.apply(.title("   "), to: "card115")
        #expect(try number(115, in: store).title != "   ")
        store.move("card115", after: "card115")
        #expect(store.notice == nil)
    }

    @Test func descriptionsDoNotOverwriteSomeoneElse() async throws {
        let store = await store()
        let card = try number(115, in: store)
        let original = try await store.loadDetail(of: card).body
        try await service.saveBody("Theirs", of: card)
        await #expect(throws: BoardStore.BodyConflict(current: "Theirs")) {
            try await store.saveBody("Mine", of: card, replacing: original)
        }
        #expect(await service.body(of: card) == "Theirs")
        try await store.saveBody("Mine", of: card, replacing: "Theirs")
        #expect(await service.body(of: card) == "Mine")
    }

    @Test func windowsLineEndingsAreNotAConflict() async throws {
        let store = await store()
        let card = try number(115, in: store)
        try await service.saveBody("a\r\nb", of: card)
        try await store.saveBody("c", of: card, replacing: "a\nb")
        #expect(await service.body(of: card) == "c")
    }

    @Test func newCardsAppearAndOpen() async throws {
        let store = await store()
        try await store.create(NewCard(title: "Fresh", values: ["status": .option("s2")]))
        #expect(store.openCardID == nil, "It opens once the form has closed")
        store.openNewCard()
        let card = try #require(store.card(store.openCardID))
        #expect((card.title, card.kind) == ("Fresh", .draft))
        await store.archive(card.id)
        #expect(store.card(card.id) == nil && store.openCardID == nil)
    }

    @Test func tryingAgainFinishesTheSameTask() async throws {
        let store = await store()
        var new = NewCard(title: "Fresh", repository: await service.repository(Demo.repository))
        await service.failNextAdd(GitHubError.offline)
        let unfinished = await #expect(throws: UnfinishedCard.self) { try await store.create(new) }
        #expect(await service.looseIssues.count == 1)
        new.made = unfinished?.made
        try await store.create(new)
        #expect(store.cards.count { $0.title == "Fresh" } == 1)
        #expect(await service.looseIssues.isEmpty)
    }

    @Test func unsentCommentsAreKept() async throws {
        let name = "dibs.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        func open() async -> BoardStore {
            let store = BoardStore(projectID: "demo", service: service, defaults: defaults)
            await store.refresh()
            return store
        }
        await open().commentDrafts["card115"] = "Half a thou"

        let store = await open()
        let card = try number(115, in: store)
        #expect(store.commentDrafts == ["card115": "Half a thou"])
        await service.failNextChange(GitHubError.offline)
        await #expect(throws: GitHubError.offline) { try await store.addComment("Half a thou", to: card) }
        #expect(store.commentDrafts["card115"] != nil)
        try await store.addComment("Half a thou", to: card)
        #expect(await open().commentDrafts.isEmpty)
    }

    @Test func anOpenCardFollowsTheArrowKeys() async {
        let store = await store()
        let groups = Grouping.groups(store.cards, by: store.columnField, today: store.today, keepsEmpty: true)
        store.moveCursor(.down, in: groups, sideBySide: true)
        #expect(store.cursor != nil && store.openCardID == nil, "Arrows alone don't open anything")
        store.openCard("card115", in: "s3")
        store.moveCursor(.down, in: groups, sideBySide: true)
        #expect(store.openCardID == "card117" && store.cursor?.cardID == "card117")
        // Opened another way, such as from a link in the panel.
        store.openCardID = "card101"
        store.moveCursor(.down, in: groups, sideBySide: true)
        #expect(store.openCardID == "card115")
    }

    /// One undo step for each change, as when a person makes them one at a time.
    private func undoable() async -> (BoardStore, UndoManager) {
        let (store, manager) = (await store(), UndoManager())
        manager.groupsByEvent = false
        store.undoManager = manager
        return (store, manager)
    }

    private func step(_ manager: UndoManager, _ change: () -> Void) {
        manager.beginUndoGrouping()
        change()
        manager.endUndoGrouping()
    }

    @Test func changesCanBeUndoneAndRedone() async throws {
        let (store, manager) = await undoable()
        let before = try number(115, in: store)
        step(manager) { store.apply(.field("status", .option("s5")), to: "card115") }
        #expect(manager.undoActionName == "Change Status")
        manager.undo()
        #expect(try number(115, in: store) == before)
        manager.redo()
        #expect(try number(115, in: store).values["status"] == .option("s5"))
        manager.undo()
        await store.waitForSaves()
        await store.refresh(everything: true)
        #expect(try number(115, in: store).values == before.values)
    }

    @Test func aDropIsUndoneInOneStep() async throws {
        let (store, manager) = await undoable()
        let before = store.cards
        let groups = Grouping.groups(store.cards, by: store.columnField, today: store.today, keepsEmpty: true)
        let review = try #require(groups.first { $0.title == "In review" })
        step(manager) { store.drop("card125", in: review, by: store.columnField, before: "card118") }
        #expect(store.cards != before)
        manager.undo()
        #expect(store.cards == before)
        #expect(!manager.canUndo)
    }

    @Test func undoLeavesSomeoneElsesChangeAlone() async throws {
        let (store, manager) = await undoable()
        let card = try number(115, in: store)
        step(manager) { store.apply(.title("Mine"), to: card.id) }
        await store.waitForSaves()
        try await service.save(.title("Theirs"), card: card, project: try #require(store.project))
        await store.refresh(everything: true)
        manager.undo()
        #expect(try number(115, in: store).title == "Theirs")
        #expect(store.notice?.tone == .info)
    }

    @Test func aRefusedEditCannotBeUndone() async throws {
        let (store, manager) = await undoable()
        await service.failNextChange(GitHubError.api("no"))
        step(manager) { store.apply(.title("Mine"), to: "card115") }
        await store.waitForSaves()
        #expect(!manager.canUndo)
    }

    @Test func archivingCanBeUndone() async throws {
        let store = await store()
        let manager = UndoManager()
        store.undoManager = manager
        let before = store.cards.map(\.id)
        await store.archive("card115")
        #expect(store.card("card115") == nil)
        manager.undo()
        for _ in 0..<200 where store.card("card115") == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(store.cards.map(\.id) == before)
        await store.refresh(everything: true)
        #expect(store.card("card115") != nil)
    }

    @Test func viewsCanBeChangedResetAndSaved() async throws {
        let store = await store()
        #expect(store.view.name == "Board" && !store.isViewChanged)
        store.view.layout = .table
        store.facets.selected["status"] = ["Done"]
        #expect(store.isViewChanged && store.visibleCards.count == 4)
        await store.saveView(named: "Finished")
        #expect(store.view.name == "Finished" && store.view.filter == "status:Done" && !store.isViewChanged)
        store.view.layout = .roadmap
        store.resetView()
        #expect(store.view.layout == .table)
    }

    @Test func snapshotsSurviveSaving() throws {
        let cache = SnapshotCache(folder: .temporaryDirectory.appending(path: UUID().uuidString))
        defer { cache.deleteAll() }
        cache.save(demo)
        #expect(cache.load("demo")?.cards == demo.cards && cache.load("demo")?.project == demo.project)
        #expect(cache.load("other") == nil)
    }
}
