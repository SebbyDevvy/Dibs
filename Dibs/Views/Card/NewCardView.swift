import SwiftUI

struct NewCardView: View {
    var store: BoardStore
    var parent: Card?

    @State private var new = NewCard()
    @State private var repositories: [String] = []
    @State private var repositoryName: String?
    @State private var isSaving = false
    @State private var error: String?
    @State private var isConfirmingDiscard = false
    @FocusState private var isTitleFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private var fields: [Field] {
        store.project?.editableFields.filter { field in
            guard new.repository != nil || field.issueFieldID == nil else { return false }
            return !field.options.isEmpty || !field.iterations.isEmpty || field.kind == .number
        } ?? []
    }

    private var hasText: Bool { !new.title.isEmpty || !new.body.isEmpty }
    /// Once part of it is on GitHub, changes here would no longer reach it.
    private var isLocked: Bool { isSaving || new.made != nil }

    private var canSave: Bool {
        !new.title.trimmingCharacters(in: .whitespaces).isEmpty && !isSaving && (repositoryName == nil || new.repository != nil)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    TextField("What needs doing?", text: $new.title, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.title2.bold())
                        .focused($isTitleFocused)
                        .disabled(isLocked)
                    if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red).textSelection(.enabled) }
                    values.disabled(isLocked)
                    MarkdownEditor(text: $new.body, prompt: "Describe it. Markdown works here.", repository: repositoryName, minHeight: 200)
                        .disabled(isLocked)
                }
                .padding(20)
            }
            .navigationTitle(parent == nil ? "New Task" : "New Sub-issue")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasText { isConfirmingDiscard = true } else { dismiss() } }
                        .disabled(isSaving)
                        .confirmationDialog(new.made == nil ? "Discard this task?" : "Stop here?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
                            Button(new.made == nil ? "Discard" : "Close", role: .destructive) { dismiss() }
                            Button(new.made == nil ? "Keep Editing" : "Go Back", role: .cancel) {}
                        } message: {
                            if new.made != nil { Text("What was already made stays on GitHub.") }
                        }
                }
                ToolbarItem(placement: .confirmationAction) { Button(isSaving ? "Adding…" : new.made == nil ? "Add" : "Try Again", action: save).disabled(!canSave) }
            }
        }
        .frame(idealWidth: 700, idealHeight: 640)
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 520)
        #endif
        .interactiveDismissDisabled(hasText)
        .task { await prepare() }
        .task(id: repositoryName) { await loadRepository() }
    }

    private var values: some View {
        VStack(alignment: .leading, spacing: 10) {
            FieldRow(name: "Repository") {
                Menu {
                    if parent == nil {
                        Button("None, keep it as a draft") { repositoryName = nil }
                        Divider()
                    }
                    ForEach(repositories, id: \.self) { name in Button(name) { repositoryName = name } }
                } label: {
                    // The menu lists full names. Here a long one would push the form off an iPhone's screen.
                    Text(repositoryName?.split(separator: "/").last.map(String.init) ?? "Draft")
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 190)
                }
                    .menuStyle(.button).buttonStyle(.glass).fixedSize()
            }
            if let types = new.repository?.types, !types.isEmpty {
                FieldRow(name: "Type") {
                    choices(new.type.map { OptionTag(name: $0.name, color: $0.color) }) {
                        ForEach(types) { type in Button(type.name) { new.type = type } }
                        Button("None") { new.type = nil }
                    }
                }
            }
            ForEach(fields) { field in FieldRow(name: field.name) { value(field) } }
            FieldRow(name: "Assignees") {
                MultiPicker(title: "Assignees", selected: new.assignees, choices: new.repository?.people ?? [store.viewer].compactMap(\.self),
                            canEdit: true, name: \.login, change: { new.assignees = $0 }) { person in
                    HStack(spacing: 6) { Avatar(person: person); Text(person.login) }
                }
            }
            if let labels = new.repository?.labels {
                FieldRow(name: "Labels") {
                    MultiPicker(title: "Labels", selected: new.labels, choices: labels, canEdit: true, name: \.name, change: { new.labels = $0 }) {
                        LabelTag(label: $0)
                    }
                }
            }
        }
    }

    @ViewBuilder private func value(_ field: Field) -> some View {
        switch field.kind {
        case .number:
            NumberField(value: { if case .number(let number) = new.values[field.id] { number } else { nil } }()) {
                new.values[field.id] = $0.map(FieldValue.number)
            }
        case .singleSelect(let options):
            let chosen = options.first { new.values[field.id] == .option($0.id) }
            choices(chosen.map { OptionTag(name: $0.name, color: $0.color) }) {
                ForEach(options) { option in Button(option.name) { new.values[field.id] = .option(option.id) } }
                Button("None") { new.values[field.id] = nil }
            }
        case .iteration(let iterations):
            let today = store.today
            let chosen = iterations.first { new.values[field.id] == .iteration($0.id) }
            choices(chosen.map { OptionTag(name: $0.title, color: nil) }) {
                ForEach(iterations.filter { $0.end > today }) { iteration in
                    Button(iteration.contains(today) ? "\(iteration.title) (current)" : iteration.title) { new.values[field.id] = .iteration(iteration.id) }
                }
                Button("None") { new.values[field.id] = nil }
            }
        default: EmptyView()
        }
    }

    private func choices(_ label: OptionTag?, @ViewBuilder _ items: () -> some View) -> some View {
        Menu(content: items) {
            if let label { label } else { Text("None").foregroundStyle(.secondary) }
        }
        .menuStyle(.button).buttonStyle(.glass).fixedSize()
    }

    private func prepare() async {
        isTitleFocused = true
        new.parentID = parent?.contentID
        // Start with the repositories this project already uses.
        let used = Set(store.cards.compactMap(\.repository)).union(store.project?.repositories ?? [])
        repositories = used.sorted()
        // The newest issue says best where the next one belongs.
        let latest = store.cards.filter { $0.kind == .issue }.max { ($0.created ?? .distantPast) < ($1.created ?? .distantPast) }
        repositoryName = parent?.repository ?? latest?.repository ?? repositories.first
        if let status = store.project?.statusField, let first = status.options.first { new.values[status.id] = .option(first.id) }
        let others = ((try? await store.service.repositories()) ?? []).filter { !used.contains($0) }
        repositories = used.sorted() + others
        if repositoryName == nil { repositoryName = repositories.first }
    }

    private func loadRepository() async {
        // Labels, people and types belong to a repository, so they can't carry over to another.
        (new.repository, new.labels, new.type) = (nil, [], nil)
        guard let repositoryName else { return }
        do { new.repository = try await store.repository(repositoryName) } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func save() {
        isSaving = true
        error = nil
        Task {
            do {
                new.title = new.title.trimmingCharacters(in: .whitespacesAndNewlines).replacing("\n", with: " ")
                try await store.create(new)
                dismiss()
            } catch {
                if let unfinished = error as? UnfinishedCard { new.made = unfinished.made }
                self.error = error.localizedDescription
            }
            isSaving = false
        }
    }
}
