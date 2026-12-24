import SwiftUI

struct RootView: View {
    var model: AppModel

    var body: some View {
        if model.account == .signedOut {
            SignInView(model: model)
        } else {
            MainView(model: model)
        }
    }
}

struct MainView: View {
    @Bindable var model: AppModel
    @State private var compactColumn = NavigationSplitViewColumn.detail

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            Sidebar(model: model) { compactColumn = .detail }
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
        } detail: {
            if let board = model.board {
                ProjectScreen(model: model, store: board)
                    // A new project starts fresh instead of inheriting the last one's scroll position.
                    .id(board.projectID)
            } else {
                ProjectPicker(model: model)
            }
        }
        .task { await model.loadProjects() }
    }
}

/// The list to choose from when no project is open.
struct ProjectPicker: View {
    var model: AppModel

    var body: some View {
        Group {
            if model.projects.isEmpty {
                if model.isLoadingProjects {
                    ProgressView("Finding your projects")
                } else {
                    ContentUnavailableView {
                        Label("No projects found", systemImage: "rectangle.on.rectangle.slash")
                    } description: {
                        Text(model.projectsError ?? "Your GitHub account doesn't have an open project yet, or this sign-in can't see it.")
                    } actions: {
                        Button("Try Again") { Task { await model.loadProjects() } }.buttonStyle(.bordered)
                        Link("Make a Project on GitHub", destination: URL(string: "https://github.com/new/project")!)
                    }
                }
            } else {
                List {
                    ForEach(Dictionary(grouping: model.projects, by: \.owner).sorted { $0.key < $1.key }, id: \.key) { owner, projects in
                        Section(owner) {
                            ForEach(projects) { project in
                                Button { model.open(projectID: project.id) } label: {
                                    Label(project.title, systemImage: "rectangle.split.3x1").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Choose a Project")
    }
}
