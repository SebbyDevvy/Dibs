import SwiftUI

/// A Markdown field with formatting buttons and a preview.
struct MarkdownEditor: View {
    @Binding var text: String
    var prompt = "Write something. Markdown works here."
    var repository: String?
    var minHeight: CGFloat = 220

    @State private var selection: TextSelection?
    @State private var isPreviewing = false
    @FocusState private var isFocused: Bool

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
                .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12))
            } else {
                TextEditor(text: $text, selection: $selection)
                    .font(.body.monospaced())
                    .focused($isFocused)
                    .scrollContentBackground(.hidden)
                    #if os(iOS)
                    .textInputAutocapitalization(.sentences)
                    #endif
                    .padding(8)
                    .frame(minHeight: minHeight)
                    .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text(prompt).foregroundStyle(.tertiary).padding(.horizontal, 13).padding(.vertical, 16).allowsHitTesting(false)
                        }
                    }
                    .onChange(of: text) { old, new in
                        guard let state = state(for: new), let next = MarkdownEditing.continueList(from: old, to: state) else { return }
                        show(next)
                    }
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            ForEach(MarkdownEditing.Action.allCases) { action in
                Button {
                    let end = text.count
                    show(MarkdownEditing.apply(action, to: state(for: text) ?? .init(text: text, selection: end..<end)))
                    isFocused = true
                } label: {
                    Image(systemName: action.icon).frame(width: 30, height: 30).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(action.title)
                .accessibilityLabel(action.title)
                .keyboardShortcut(action.shortcut)
            }
        }
    }

    private func state(for text: String) -> MarkdownEditing.State? {
        guard case .selection(let range)? = selection?.indices, range.upperBound <= text.endIndex else { return nil }
        let start = text.distance(from: text.startIndex, to: range.lowerBound)
        return .init(text: text, selection: start..<(start + text.distance(from: range.lowerBound, to: range.upperBound)))
    }

    private func show(_ state: MarkdownEditing.State) {
        text = state.text
        let start = state.text.index(state.text.startIndex, offsetBy: state.selection.lowerBound)
        let end = state.text.index(start, offsetBy: state.selection.count)
        selection = TextSelection(range: start..<end)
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
