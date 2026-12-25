#if DEBUG
import SwiftUI

/// Shows one screen of the demo project.
private struct DemoScreen<Content: View>: View {
    @State private var store = BoardStore(projectID: "demo", service: DemoService(), viewer: DemoService.viewer)
    var card: Int?
    @ViewBuilder var content: (BoardStore, Card?) -> Content

    var body: some View {
        ZStack {
            if store.project != nil { content(store, store.cards.first { $0.number == card }) }
        }
        .task {
            await store.refresh()
            if let card = store.cards.first(where: { $0.number == card }) { _ = try? await store.loadDetail(of: card) }
        }
    }
}

private struct DemoProject: View {
    /// Keeps its own sign-in and settings, so a preview never shows the account of an installed copy.
    @State private var model = AppModel(tokens: TokenStore(service: "dibs.previews"), defaults: UserDefaults(suiteName: "dibs.previews")!)
    var view: String
    var card: Int?

    var body: some View {
        RootView(model: model).task {
            model.startDemo()
            guard let board = model.board else { return }
            await board.refresh()
            if let view = board.project?.allViews.first(where: { $0.id == view }) { board.open(view) }
            board.openCardID = board.cards.first { $0.number == card }?.id
        }
    }
}

#Preview("Board", traits: .fixedLayout(width: 1280, height: 800)) { DemoProject(view: "builtin.board") }
#Preview("Roadmap", traits: .fixedLayout(width: 1280, height: 800)) { DemoProject(view: "builtin.roadmap") }
#Preview("Table") { DemoProject(view: "v2") }
#Preview("Card open", traits: .fixedLayout(width: 1280, height: 800)) { DemoProject(view: "builtin.board", card: 118) }
#Preview("Card") { DemoScreen(card: 118) { store, card in if let card { CardDetailView(store: store, card: card) } } }
#Preview("Editor") { DemoScreen(card: 118) { store, card in if let card { DescriptionEditor(store: store, card: card, original: Demo.body(card)) } } }
#Preview("New task", traits: .fixedLayout(width: 700, height: 640)) { DemoScreen { store, _ in NewCardView(store: store) } }
#endif
