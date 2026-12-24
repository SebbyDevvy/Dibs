import SwiftUI

@main
struct DibsApp: App {
    @State private var model = AppModel()

    /// The unit tests launch the app too, and must not load a real project.
    private let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    var body: some Scene {
        #if os(macOS)
        Window(AppConfig.name, id: "main") { content }
            .defaultSize(width: 1440, height: 860)
            .commands { ProjectCommands(model: model) }
        #else
        WindowGroup { content }
            .commands { ProjectCommands(model: model) }
        #endif
    }

    @ViewBuilder private var content: some View {
        if isTesting { Text("Running tests") } else { RootView(model: model) }
    }
}

struct ProjectCommands: Commands {
    var model: AppModel

    var body: some Commands {
        SidebarCommands()
        InspectorCommands()
        CommandGroup(replacing: .newItem) {
            Button("New Task") { model.isCreating = true }
                .keyboardShortcut("n")
                .disabled(model.board?.project?.canEdit != true)
        }
        CommandGroup(after: .textEditing) {
            Button("Find Cards") { model.board?.find() }
                .keyboardShortcut("f")
                .disabled(model.board?.project == nil || model.isCreating)
        }
        CommandGroup(replacing: .help) { FeedbackLink() }
        CommandGroup(after: .toolbar) {
            Button("Refresh") {
                if let board = model.board { Task { await board.refresh(everything: true) } }
            }
            .keyboardShortcut("r")
            Divider()
            if let board = model.board, let project = board.project {
                ForEach(Array(project.allViews.prefix(9).enumerated()), id: \.element.id) { index, view in
                    Button(view.name) { board.open(view) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                }
                Divider()
            }
        }
    }
}
