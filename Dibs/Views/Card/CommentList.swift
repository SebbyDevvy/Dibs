import SwiftUI

struct CommentList: View {
    var store: BoardStore
    var card: Card
    var detail: CardDetail

    @State private var draft = ""
    @State private var editing: CardDetail.Comment?
    @State private var deleting: CardDetail.Comment?
    @State private var isSending = false
    @State private var error: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Comments") {}
            if detail.hiddenCommentCount > 0, let url = card.url {
                Button("See \(detail.hiddenCommentCount) older comments on GitHub") { openURL.external(url) }.buttonStyle(.glass)
            }
            ForEach(detail.comments) { comment in row(comment) }
            VStack(alignment: .trailing, spacing: 8) {
                TextField("Add a comment", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(2...10)
                    .padding(12)
                    .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
                if let error { Text(error).font(.callout).foregroundStyle(.red) }
                if !draft.isEmpty {
                    Button(isSending ? "Sending…" : "Comment", action: send).buttonStyle(.glassProminent).disabled(isSending)
                }
            }
        }
        .sheet(item: $editing) { CommentEditor(store: store, card: card, comment: $0) }
        .confirmationDialog("Delete this comment?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { comment in
            Button("Delete", role: .destructive) { perform { try await store.deleteComment(comment.id, on: card) } }
        } message: { _ in
            Text("It's removed from GitHub too, and can't be brought back.")
        }
    }

    private func row(_ comment: CardDetail.Comment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let author = comment.author { Avatar(person: author, size: 26) }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(comment.author?.login ?? "Someone").fontWeight(.semibold)
                    Text(comment.created, format: .relative(presentation: .named)).foregroundStyle(.secondary)
                    Spacer()
                    if comment.canEdit {
                        Menu {
                            Button("Edit", systemImage: "pencil") { editing = comment }
                            Button("Delete…", systemImage: "trash", role: .destructive) { deleting = comment }
                        } label: { Image(systemName: "ellipsis").frame(width: 24, height: 20).contentShape(.rect) }
                            .menuIndicator(.hidden)
                            .buttonStyle(.plain)
                            .fixedSize()
                            .accessibilityLabel("Comment options")
                    }
                }
                .font(.callout)
                MarkdownView(source: comment.body, repository: card.repository, html: comment.html)
            }
        }
    }

    private func send() {
        perform {
            try await store.addComment(draft, to: card)
            draft = ""
        }
    }

    private func perform(_ work: @escaping () async throws -> Void) {
        isSending = true
        error = nil
        Task {
            do { try await work() } catch { self.error = error.localizedDescription }
            isSending = false
        }
    }
}

private struct CommentEditor: View {
    var store: BoardStore
    var card: Card
    var comment: CardDetail.Comment

    @State private var text = ""
    @State private var isSaving = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading) {
                if let error { Text(error).foregroundStyle(.red) }
                MarkdownEditor(text: $text, repository: card.repository)
            }
            .padding(18)
            .navigationTitle("Edit Comment")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(isSaving || text.isEmpty) }
            }
        }
        .frame(idealWidth: 640, idealHeight: 420)
        .interactiveDismissDisabled(text != comment.body)
        .onAppear { text = comment.body }
    }

    private func save() {
        isSaving = true
        Task {
            do {
                try await store.editComment(comment.id, body: text, on: card)
                dismiss()
            } catch { self.error = error.localizedDescription }
            isSaving = false
        }
    }
}
