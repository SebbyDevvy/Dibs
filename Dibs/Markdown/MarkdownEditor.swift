import SwiftUI

/// A Markdown field with formatting buttons and a preview.
struct MarkdownEditor: View {
    @Binding var text: String
    var prompt = "Write something. Markdown works here."
    var repository: String?
    var minHeight: CGFloat = 220

    @State private var proxy = MarkdownTextView.Proxy()
    @State private var isPreviewing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            toolbar {
                Picker("Mode", selection: $isPreviewing) {
                    Text("Write").tag(false)
                    Text("Preview").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                if !isPreviewing {
                    ScrollView(.horizontal) { buttons }.scrollIndicators(.hidden)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isPreviewing {
                ScrollView {
                    Group {
                        if text.isEmpty {
                            Text("Nothing to preview").foregroundStyle(.secondary)
                        } else {
                            MarkdownView(source: text, repository: repository)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
                .frame(minHeight: minHeight)
                .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: Radius.card))
            } else {
                MarkdownTextView(text: $text, proxy: proxy)
                    .frame(minHeight: minHeight)
                    .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: Radius.card))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text(prompt).foregroundStyle(.tertiary).padding(.horizontal, 13).padding(.vertical, 16).allowsHitTesting(false)
                        }
                    }
            }
        }
    }

    /// On iPad the buttons get their own row, so all of them show at once.
    private var toolbar: AnyLayout {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad { return AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) }
        #endif
        return AnyLayout(HStackLayout(spacing: 12))
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            ForEach(MarkdownEditing.Action.allCases) { action in
                Button { proxy.apply(action) } label: {
                    Image(systemName: action.icon).tapArea()
                }
                .buttonStyle(.plain)
                .help(action.title)
                .accessibilityLabel(action.title)
                .keyboardShortcut(action.shortcut)
            }
        }
    }
}

private extension MarkdownEditing.Action {
    var shortcut: KeyboardShortcut? {
        switch self {
        case .bold: KeyboardShortcut("b")
        case .italic: KeyboardShortcut("i")
        case .link: KeyboardShortcut("k")
        default: nil
        }
    }
}
