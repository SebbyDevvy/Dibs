import SwiftUI

struct Sidebar: View {
    var model: AppModel
    /// Called when a view is picked, so iPhone can slide over to it.
    var onPick: () -> Void

    var body: some View {
        List {
            if let store = model.board, let project = store.project {
                Section("Views") { rows(project.builtInViews, store) }
                if !project.views.isEmpty {
                    Section("Saved on GitHub") { rows(project.views, store) }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(AppConfig.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .safeAreaInset(edge: .top, spacing: 0) { projectMenu }
        .safeAreaInset(edge: .bottom, spacing: 0) { accountMenu }
    }

    private func rows(_ views: [SavedView], _ store: BoardStore) -> some View {
        ForEach(views) { view in
            let isOpen = store.view.id == view.id
            Button {
                store.open(view)
                onPick()
            } label: {
                HStack {
                    Label(view.name, systemImage: view.layout.icon)
                    Spacer()
                    Text(store.count(in: view), format: .number).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .listRowBackground(RoundedRectangle(cornerRadius: 8).fill(isOpen ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.clear)))
            .accessibilityAddTraits(isOpen ? .isSelected : [])
        }
    }

    private var projectMenu: some View {
        Menu {
            ForEach(Dictionary(grouping: model.projects, by: \.owner).sorted { $0.key < $1.key }, id: \.key) { owner, projects in
                Section(owner) {
                    ForEach(projects) { project in
                        Button {
                            model.open(projectID: project.id)
                            onPick()
                        } label: {
                            if project.id == model.board?.projectID { Label(project.title, systemImage: "checkmark") } else { Text(project.title) }
                        }
                    }
                }
            }
            Divider()
            Button("Look for New Projects") { Task { await model.loadProjects() } }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.board?.project?.title ?? "Choose a project").fontWeight(.semibold).lineLimit(1)
                    if let owner = model.board?.project?.owner { Text(owner).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
        .padding(10)
        .accessibilityLabel("Project")
        .accessibilityValue(model.board?.project?.title ?? "None")
    }

    private var accountMenu: some View {
        Menu {
            if let login = model.viewer?.login, model.account == .gitHub {
                Link("Open GitHub Profile", destination: URL(string: "https://github.com/\(login)")!)
            }
            FeedbackLink()
            Divider()
            Button(model.account == .demo ? "Leave the Demo" : "Sign Out", role: .destructive) { model.signOut() }
        } label: {
            HStack(spacing: 9) {
                if let viewer = model.viewer { Avatar(person: viewer, size: 26) }
                Text(model.account == .demo ? "Demo" : model.viewer?.name ?? model.viewer?.login ?? "Account").lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(10)
    }
}

extension SavedView.Layout {
    var icon: String {
        switch self {
        case .board: "rectangle.split.3x1"
        case .table: "list.bullet.rectangle"
        case .roadmap: "chart.bar.xaxis"
        case .insights: "chart.xyaxis.line"
        }
    }

    var title: String { rawValue.capitalized }
}
