import SwiftUI

/// Everything about one card, all of it editable. A side panel on Mac and iPad, a sheet on iPhone.
struct CardDetailView: View {
    var store: BoardStore
    var card: Card

    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var title = ""
    @State private var loadError: String?
    @State private var isEditingBody = false
    @State private var isAddingSubIssue = false
    @State private var isConfirmingArchive = false
    @FocusState private var isTitleFocused: Bool

    private var detail: CardDetail? { store.details[card.id] }
    private var canEdit: Bool { store.project?.canEdit == true && card.canEditContent }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                titleField
                if let project = store.project { FieldList(store: store, project: project, card: card) }
                Divider()
                description
                if let detail {
                    if !detail.subIssues.isEmpty || card.kind == .issue { subIssues(detail) }
                    if !card.pullRequests.isEmpty { pullRequests }
                    if card.kind != .draft { CommentList(store: store, card: card, detail: detail) }
                }
            }
            .padding([.horizontal, .top], 18)
            .padding(.bottom, 10)
        }
        // Part of the bottom margin, so the keyboard leaves room for all of the send button.
        .safeAreaPadding(.bottom, 8)
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task(id: card.updated) { await load() }
        .onAppear { title = card.title }
        .onChange(of: card.title) { if !isTitleFocused { title = card.title } }
        .onDisappear(perform: saveTitle)
        .sheet(isPresented: $isEditingBody) {
            if let detail { DescriptionEditor(store: store, card: card, original: detail.body) }
        }
        .sheet(isPresented: $isAddingSubIssue, onDismiss: store.openNewCard) { NewCardView(store: store, parent: card) }
        .confirmationDialog("Archive this card?", isPresented: $isConfirmingArchive) {
            Button("Archive") { Task { await store.archive(card.id) } }
        } message: {
            Text("It leaves the project but stays on GitHub. You can bring it back from the project's archive there.")
        }
    }

    private func load() async {
        do {
            // Someone going through cards with the arrow keys shouldn't load each one they pass.
            if store.showsCursor { try await Task.sleep(for: .milliseconds(250)) }
            _ = try await store.loadDetail(of: card)
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            stateMenu
            Text(card.reference).lineLimit(1).truncationMode(.head).foregroundStyle(.secondary).textSelection(.enabled)
            Spacer()
            Menu {
                if let url = card.url {
                    Button("Open on GitHub", systemImage: "arrow.up.right.square") { openURL.external(url) }
                    Button("Copy Link", systemImage: "link") { Clipboard.copy(url.absoluteString) }
                }
                if store.project?.canEdit == true {
                    Divider()
                    Button("Archive…", systemImage: "archivebox") { isConfirmingArchive = true }
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 22, height: 22)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .fixedSize()
            .accessibilityLabel("More")
            Button("Close", systemImage: "xmark") { store.openCardID = nil }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder private var stateMenu: some View {
        let label = Label(card.stateName, systemImage: card.icon).foregroundStyle(card.iconColor).font(.callout.weight(.semibold))
        if card.kind == .issue, canEdit {
            Menu {
                if card.isOpen {
                    Button("Close as Done", systemImage: "checkmark.circle") { store.apply(.state(.completed), to: card.id) }
                    Button("Close as Not Planned", systemImage: "slash.circle") { store.apply(.state(.notPlanned), to: card.id) }
                } else {
                    Button("Reopen", systemImage: "arrow.uturn.backward.circle") { store.apply(.state(.open), to: card.id) }
                }
            } label: { label }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .fixedSize()
        } else {
            label
        }
    }

    @ViewBuilder private var titleField: some View {
        if canEdit {
            TextField("Title", text: $title, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.title2.bold())
                .focused($isTitleFocused)
                .submitLabel(.done)
                .onChange(of: title) { _, new in
                    // A title is one line, so Return means finished.
                    guard new.contains("\n") else { return }
                    // Not in this update: the field would keep showing the empty line.
                    Task {
                        title = new.replacing("\n", with: "")
                        isTitleFocused = false
                        saveTitle()
                    }
                }
                .onChange(of: isTitleFocused) { if !isTitleFocused { saveTitle() } }
        } else {
            Text(card.title).font(.title2.bold()).textSelection(.enabled)
        }
    }

    private func saveTitle() {
        let new = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canEdit, !new.isEmpty else {
            title = card.title
            return
        }
        store.apply(.title(new), to: card.id)
    }

    // MARK: Description

    private var description: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Description") {
                if canEdit, detail != nil {
                    Button("Edit", systemImage: "pencil") { isEditingBody = true }.buttonStyle(.glass)
                }
            }
            if let detail {
                if detail.body.isEmpty {
                    Text("No description").foregroundStyle(.secondary)
                } else {
                    MarkdownView(source: detail.body, repository: card.repository, html: detail.html, onChange: canEdit ? { check($0) } : nil)
                }
            } else if let loadError {
                Text(loadError).foregroundStyle(.secondary)
                Button("Try Again") { Task { await load() } }.buttonStyle(.glass)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
    }

    /// Saves a checkbox changed in the description.
    private func check(_ body: String) {
        guard let original = detail?.body else { return }
        Task {
            do { try await store.saveBody(body, of: card, replacing: original) } catch {
                await load()
                store.notice = .init(tone: .problem, text: error is BoardStore.BodyConflict
                    ? "Someone changed the description on GitHub, so it was loaded again. Check the box once more."
                    : "Couldn't change the checkbox. \(error.localizedDescription)")
            }
        }
    }

    // MARK: Related work

    private func subIssues(_ detail: CardDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Sub-issues", detail: detail.subIssues.isEmpty ? nil : "\(detail.subIssues.count { !$0.isOpen }) of \(detail.subIssues.count)") {
                if canEdit { Button("Add", systemImage: "plus") { isAddingSubIssue = true }.buttonStyle(.glass) }
            }
            ForEach(detail.subIssues) { issue in
                Button {
                    if let card = store.card(contentID: issue.id) { store.openCardID = card.id } else { openURL.external(issue.url) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: issue.isOpen ? "smallcircle.filled.circle" : "checkmark.circle")
                            .foregroundStyle(issue.isOpen ? .green : .purple)
                            .accessibilityLabel(issue.isOpen ? "Open" : "Done")
                        Text(issue.title).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Text("#\(String(issue.number))").foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var pullRequests: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Pull requests") {}
            ForEach(card.pullRequests, id: \.url) { request in
                Button { openURL.external(request.url) } label: {
                    Label("#\(String(request.number))\(request.isDraft ? " (draft)" : "")", systemImage: request.state == .merged ? "arrow.triangle.merge" : "arrow.triangle.pull")
                        .foregroundStyle(request.state == .merged ? .purple : request.state == .open ? .green : .red)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct SectionTitle<Accessory: View>: View {
    var title: String
    var detail: String?
    var accessory: Accessory

    init(_ title: String, detail: String? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.detail = detail
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).foregroundStyle(.secondary).monospacedDigit() }
            Spacer()
            accessory
        }
    }
}

/// The description in a window of its own, because a side panel is too narrow to write in.
struct DescriptionEditor: View {
    var store: BoardStore
    var card: Card
    @State var original: String

    @State private var text: String
    @State private var isSaving = false
    @State private var error: String?
    @State private var conflict: String?
    @State private var isConfirmingDiscard = false
    @Environment(\.dismiss) private var dismiss

    init(store: BoardStore, card: Card, original: String) {
        self.store = store
        self.card = card
        _original = State(initialValue: original)
        _text = State(initialValue: original)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                MarkdownEditor(text: $text, repository: card.repository, minHeight: 260)
            }
            .padding(18)
            .navigationTitle(card.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if text == original { dismiss() } else { isConfirmingDiscard = true } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save") { save(replacing: original) }.disabled(isSaving || text == original)
                }
            }
        }
        .frame(idealWidth: 780, idealHeight: 620)
        #if os(macOS)
        .frame(minWidth: 600, minHeight: 460)
        #endif
        .interactiveDismissDisabled(text != original)
        .confirmationDialog("Discard your changes?", isPresented: $isConfirmingDiscard) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        }
        .alert("The description changed on GitHub", isPresented: Binding { conflict != nil } set: { if !$0 { conflict = nil } }, presenting: conflict) { current in
            Button("Replace It with Mine", role: .destructive) { save(replacing: current) }
            Button("Copy Mine and Load Theirs") {
                Clipboard.copy(text)
                (original, text) = (current, current)
            }
            Button("Keep Editing", role: .cancel) {}
        } message: { _ in
            Text("Someone saved a different version while you were writing.")
        }
    }

    private func save(replacing original: String) {
        isSaving = true
        error = nil
        Task {
            do {
                try await store.saveBody(text, of: card, replacing: original)
                dismiss()
            } catch let found as BoardStore.BodyConflict {
                conflict = found.current
            } catch {
                self.error = error.localizedDescription
            }
            isSaving = false
        }
    }
}
