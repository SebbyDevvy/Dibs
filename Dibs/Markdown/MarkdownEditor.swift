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
            HStack(spacing: 12) {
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
                Spacer(minLength: 0)
            }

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

    private var buttons: some View {
        HStack(spacing: 2) {
            ForEach(MarkdownEditing.Action.allCases) { action in
                Button { proxy.apply(action) } label: {
                    Image(systemName: action.icon).frame(width: 30, height: 30).contentShape(.rect)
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
