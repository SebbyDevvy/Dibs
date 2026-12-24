import SwiftUI

/// The system's own text view. SwiftUI's `TextEditor` drops letters typed fast when it's also told where the cursor goes.
struct MarkdownTextView {
    @Binding var text: String
    var proxy: Proxy

    /// Lets the formatting buttons reach the text view, which knows the selection.
    final class Proxy {
        fileprivate weak var coordinator: Coordinator?
        func apply(_ action: MarkdownEditing.Action) { coordinator?.apply(action) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject {
        var text: Binding<String>
        #if os(macOS)
        fileprivate weak var view: NSTextView?
        #else
        fileprivate weak var view: UITextView?
        #endif

        init(text: Binding<String>) { self.text = text }

        fileprivate func apply(_ action: MarkdownEditing.Action) {
            guard let state = current else { return }
            show(MarkdownEditing.apply(action, to: state))
            focus()
        }

        fileprivate func textChanged() {
            // Languages that compose letters aren't finished typing yet.
            guard !isComposing, let state = current else { return }
            if let next = MarkdownEditing.continueList(from: text.wrappedValue, to: state) { return show(next) }
            text.wrappedValue = state.text
        }

        /// Replaces only what differs, so Undo takes back one step and the text doesn't jump.
        private func show(_ state: MarkdownEditing.State) {
            guard let old = current?.text else { return }
            text.wrappedValue = state.text
            let change = MarkdownEditing.change(from: old, to: state.text)
            if change.range.length > 0 || !change.new.isEmpty { replace(change.range, with: change.new) }
            select(state.nsSelection)
        }
    }
}

#if os(macOS)
extension MarkdownTextView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = true
        view.usesFindBar = true
        view.font = .monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular)
        view.textColor = .labelColor
        view.textContainerInset = NSSize(width: 8, height: 12)
        // Curly quotes and long dashes break Markdown.
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.string = text
        view.delegate = context.coordinator
        context.coordinator.view = view
        proxy.coordinator = context.coordinator
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.view?.isEditable = context.environment.isEnabled
        context.coordinator.text = $text
        proxy.coordinator = context.coordinator
        guard let view = context.coordinator.view, !view.hasMarkedText(), view.string != text else { return }
        view.string = text
    }
}

extension MarkdownTextView.Coordinator: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) { textChanged() }

    private var isComposing: Bool { view?.hasMarkedText() == true }
    private var current: MarkdownEditing.State? { view.flatMap { .init(text: $0.string, nsSelection: $0.selectedRange()) } }
    private func focus() { view?.window?.makeFirstResponder(view) }
    private func select(_ range: NSRange) {
        view?.setSelectedRange(range)
        view?.scrollRangeToVisible(range)
    }
    private func replace(_ range: NSRange, with new: String) { view?.insertText(new, replacementRange: range) }
}
#else
extension MarkdownTextView: UIViewRepresentable {
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        let size = UIFont.preferredFont(forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).pointSize
        view.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedSystemFont(ofSize: size, weight: .regular))
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 16, left: 8, bottom: 16, right: 8)
        view.autocapitalizationType = .sentences
        // Curly quotes and long dashes break Markdown.
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.text = text
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.view = view
        proxy.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        view.isEditable = context.environment.isEnabled
        context.coordinator.text = $text
        proxy.coordinator = context.coordinator
        if view.markedTextRange == nil, view.text != text { view.text = text }
    }
}

extension MarkdownTextView.Coordinator: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) { textChanged() }

    private var isComposing: Bool { view?.markedTextRange != nil }
    private var current: MarkdownEditing.State? { view.flatMap { .init(text: $0.text, nsSelection: $0.selectedRange) } }
    private func focus() { view?.becomeFirstResponder() }
    private func select(_ range: NSRange) {
        view?.selectedRange = range
        view?.scrollRangeToVisible(range)
    }
    private func replace(_ range: NSRange, with new: String) {
        guard let view, let start = view.position(from: view.beginningOfDocument, offset: range.location),
              let end = view.position(from: start, offset: range.length), let place = view.textRange(from: start, to: end) else { return }
        view.replace(place, withText: new)
    }
}
#endif
