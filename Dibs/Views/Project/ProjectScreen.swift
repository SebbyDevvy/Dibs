import SwiftUI

struct ProjectScreen: View {
    @Bindable var model: AppModel
    @Bindable var store: BoardStore

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.undoManager) private var undoManager
    @FocusState private var focus: ProjectFocus?
    @State private var isNamingView = false
    @State private var viewName = ""

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.page)
            .safeAreaInset(edge: .top, spacing: 0) {
                // Insights count every card in a sprint, so there's nothing there to search or filter.
                if store.project != nil, store.view.layout != .insights {
                    FilterBar(store: store, focus: $focus) {
                        viewName = ""
                        isNamingView = true
                    }
                }
            }
            .overlay(alignment: .bottom) { notices }
            .navigationTitle(store.view.name.isEmpty ? AppConfig.name : store.view.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { toolbar }
            .onChange(of: undoManager, initial: true) { store.undoManager = undoManager }
            .onChange(of: store.findRequests) { focus = .search }
            // Opening or closing a card hands the arrow keys back to the board.
            .onChange(of: store.openCardID) { focus = .cards }
            .inspector(isPresented: isCardOpen) {
                if let card = store.card(store.openCardID) {
                    CardDetailView(store: store, card: card)
                        .id(card.id)
                        .inspectorColumnWidth(min: 340, ideal: 430, max: 640)
                }
            }
            .sheet(isPresented: $model.isCreating, onDismiss: store.openNewCard) { NewCardView(store: store) }
            .alert("Save as a new view", isPresented: $isNamingView) {
                TextField("Name", text: $viewName)
                Button("Save") { Task { await store.saveView(named: viewName) } }.disabled(viewName.isEmpty)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Saves this layout and filter to the project on GitHub, where everyone on it can use them.")
            }
            .environment(\.openURL, OpenURLAction { url in
                // Links to a card on this project open here instead of in the browser.
                guard let card = store.cards.first(where: { $0.url == url }) else { return .systemAction }
                store.openCardID = card.id
                return .handled
            })
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    await store.refresh()
                    try? await Task.sleep(for: store.refreshDelay)
                }
            }
    }

    private var isCardOpen: Binding<Bool> {
        Binding { store.card(store.openCardID) != nil } set: { if !$0 { store.openCardID = nil } }
    }

    @ViewBuilder private var content: some View {
        if let project = store.project {
            let cards = store.visibleCards
            if cards.isEmpty, !store.isRefreshing, store.view.layout != .board {
                ContentUnavailableView {
                    Label("No cards here", systemImage: "tray")
                } description: {
                    Text(store.isFiltering ? "Nothing matches the filters." : "This view is empty.")
                } actions: {
                    if store.isFiltering || store.isViewChanged { Button("Reset the View") { store.resetView() }.buttonStyle(.bordered) }
                }
            } else {
                switch store.view.layout {
                case .board: BoardLayout(store: store, project: project, cards: cards, focus: $focus)
                case .table: TableLayout(store: store, project: project, cards: cards, focus: $focus)
                case .roadmap: RoadmapLayout(store: store, project: project, cards: cards)
                case .insights: InsightsLayout(store: store, project: project, cards: cards)
                }
            }
        } else if let error = store.loadError {
            ContentUnavailableView {
                Label("Couldn't load the project", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                if store.needsSignIn {
                    Button("Sign In Again") { model.signOut() }.buttonStyle(.borderedProminent)
                } else {
                    Button("Try Again") { Task { await store.refresh() } }.buttonStyle(.borderedProminent)
                }
            }
        } else {
            ProgressView("Loading the project")
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem {
            Button("Refresh", systemImage: "arrow.clockwise") { Task { await store.refresh(everything: true) } }
                .symbolEffect(.rotate, options: .repeat(.continuous), isActive: store.isRefreshing)
                .help("Refresh (⌘R)")
        }
        ToolbarSpacer(.fixed)
        ToolbarItem(placement: .primaryAction) {
            Button("New Task", systemImage: "plus") { model.isCreating = true }
                .disabled(store.project?.canEdit != true)
                .help("New task (⌘N)")
        }
    }

    @ViewBuilder private var notices: some View {
        if let notice = store.notice {
            NoticeBar(icon: notice.tone == .problem ? "exclamationmark.triangle.fill" : "info.circle", text: notice.text) { store.notice = nil }
                .task(id: notice.id) {
                    // Problems stay until dismissed.
                    guard notice.tone == .info else { return }
                    try? await Task.sleep(for: .seconds(6))
                    if !Task.isCancelled, store.notice?.id == notice.id { store.notice = nil }
                }
        } else if let error = store.loadError, let snapshot = store.snapshot {
            NoticeBar(
                icon: "wifi.exclamationmark",
                text: "Showing cards from \(snapshot.loadedAt.formatted(date: .abbreviated, time: .shortened)). \(error)",
                action: store.needsSignIn ? ("Sign In", { model.signOut() }) : nil
            )
        }
    }
}
