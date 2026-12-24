import Foundation

/// What the formatting buttons do, kept apart from any text field so it can be tested.
nonisolated enum MarkdownEditing {
    enum Action: String, CaseIterable, Identifiable, Sendable {
        case heading, bold, italic, strikethrough, code, link, quote, bullets, numbers, checklist
        var id: Self { self }

        var title: String {
            switch self {
            case .heading: "Heading"
            case .bold: "Bold"
            case .italic: "Italic"
            case .strikethrough: "Strikethrough"
            case .code: "Code"
            case .link: "Link"
            case .quote: "Quote"
            case .bullets: "Bulleted list"
            case .numbers: "Numbered list"
            case .checklist: "Checklist"
            }
        }

        var icon: String {
            switch self {
            case .heading: "number"
            case .bold: "bold"
            case .italic: "italic"
            case .strikethrough: "strikethrough"
            case .code: "chevron.left.forwardslash.chevron.right"
            case .link: "link"
            case .quote: "text.quote"
            case .bullets: "list.bullet"
            case .numbers: "list.number"
            case .checklist: "checklist"
            }
        }
    }

    /// Text and the selected part of it, in characters.
    struct State: Equatable, Sendable {
        var text: String
        var selection: Range<Int>
    }

    /// The one stretch of text that differs, counted the way the system's text views do.
    static func change(from old: String, to new: String) -> (range: NSRange, new: String) {
        let start = old.commonPrefix(with: new, options: .literal)
        let (oldRest, newRest) = (old.dropFirst(start.count), new.dropFirst(start.count))
        let tail = zip(oldRest.reversed(), newRest.reversed()).prefix { $0 == $1 }.count
        return (NSRange(location: start.utf16.count, length: oldRest.dropLast(tail).utf16.count), String(newRest.dropLast(tail)))
    }

    static func apply(_ action: Action, to state: State) -> State {
        switch action {
        case .bold: wrap(state, "**")
        case .italic: wrap(state, "_")
        case .strikethrough: wrap(state, "~~")
        case .code: selected(state).contains("\n") ? fence(state) : wrap(state, "`")
        case .link: link(state)
        case .heading: prefix(state) { _ in "### " }
        case .quote: prefix(state) { _ in "> " }
        case .bullets: prefix(state) { _ in "- " }
        case .numbers: prefix(state) { "\($0 + 1). " }
        case .checklist: prefix(state) { _ in "- [ ] " }
        }
    }

    private static func index(_ offset: Int, _ text: String) -> String.Index {
        text.index(text.startIndex, offsetBy: offset, limitedBy: text.endIndex) ?? text.endIndex
    }

    private static func range(_ state: State) -> Range<String.Index> {
        index(state.selection.lowerBound, state.text)..<index(state.selection.upperBound, state.text)
    }

    private static func selected(_ state: State) -> Substring { state.text[range(state)] }

    /// Adds marks around the selection, or takes them away when they're already there.
    private static func wrap(_ state: State, _ mark: String) -> State {
        let range = range(state)
        let (before, inside, after) = (state.text[..<range.lowerBound], state.text[range], state.text[range.upperBound...])
        let (start, length, size) = (state.selection.lowerBound, inside.count, mark.count)
        if before.hasSuffix(mark), after.hasPrefix(mark) {
            return State(text: "\(before.dropLast(size))\(inside)\(after.dropFirst(size))", selection: (start - size)..<(start - size + length))
        }
        return State(text: "\(before)\(mark)\(inside)\(mark)\(after)", selection: (start + size)..<(start + size + length))
    }

    private static func fence(_ state: State) -> State {
        let range = range(state)
        let start = state.selection.lowerBound
        let lead = start == 0 || state.text[..<range.lowerBound].hasSuffix("\n") ? "```\n" : "\n```\n"
        let inside = state.text[range]
        return State(
            text: "\(state.text[..<range.lowerBound])\(lead)\(inside)\n```\(state.text[range.upperBound...])",
            selection: (start + lead.count)..<(start + lead.count + inside.count)
        )
    }

    private static func link(_ state: State) -> State {
        let range = range(state)
        let inside = state.text[range]
        let start = state.selection.lowerBound
        let isAddress = inside.hasPrefix("http://") || inside.hasPrefix("https://")
        let new = isAddress ? "[](\(inside))" : "[\(inside)](url)"
        let text = "\(state.text[..<range.lowerBound])\(new)\(state.text[range.upperBound...])"
        // Select what still has to be typed.
        if isAddress { return State(text: text, selection: (start + 1)..<(start + 1)) }
        let address = start + inside.count + 3
        return State(text: text, selection: address..<(address + 3))
    }

    private static var markers: Regex<Substring> { /^(?:#{1,6}\s+|>\s?|[-*+]\s+\[[ xX]\]\s+|[-*+]\s+|\d+[.)]\s+)/ }

    /// Starts every selected line with a mark. Lines that all have it already lose it instead.
    private static func prefix(_ state: State, _ mark: (Int) -> String) -> State {
        let range = range(state)
        let text = state.text
        let start = text[..<range.lowerBound].lastIndex(of: "\n").map(text.index(after:)) ?? text.startIndex
        let end = text[range.upperBound...].firstIndex(of: "\n") ?? text.endIndex
        let lines = text[start..<end].split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        let hasAll = lines.enumerated().allSatisfy { index, line in
            line.firstMatch(of: markers).map { String($0.output) == mark(index) } ?? false
        }
        let new = lines.enumerated().map { index, line in
            let bare = line.replacing(markers, with: "", maxReplacements: 1)
            return hasAll ? bare : mark(index) + bare
        }.joined(separator: "\n")

        let offset = text.distance(from: text.startIndex, to: start)
        let finish = offset + new.count
        let caret = state.selection.isEmpty && lines.count == 1 ? finish..<finish : offset..<finish
        return State(text: "\(text[..<start])\(new)\(text[end...])", selection: caret)
    }

    /// Carries a list on when Return is pressed at the end of an item, and ends it on an empty one.
    /// Returns nil when there's nothing to do.
    static func continueList(from old: String, to state: State) -> State? {
        let caret = state.selection.lowerBound
        guard state.selection.isEmpty, caret > 0, state.text.count == old.count + 1 else { return nil }
        let end = index(caret - 1, state.text)
        guard state.text[end] == "\n" else { return nil }
        let start = state.text[..<end].lastIndex(of: "\n").map(state.text.index(after:)) ?? state.text.startIndex
        let line = state.text[start..<end]
        guard let match = line.firstMatch(of: /^(?<indent>\s*)(?<mark>[-*+]|(?<number>\d+)(?<dot>[.)]))(?<box>\s+\[[ xX]\])?\s+(?<rest>.*)$/) else { return nil }

        if match.rest.isEmpty {
            let offset = state.text.distance(from: state.text.startIndex, to: start)
            return State(text: "\(state.text[..<start])\(state.text[state.text.index(after: end)...])", selection: offset..<offset)
        }
        let mark = match.number.flatMap { Int($0) }.map { "\($0 + 1)\(match.dot ?? ".")" } ?? String(match.mark)
        let new = "\(match.indent)\(mark)\(match.box == nil ? "" : " [ ]") "
        let after = state.text.index(after: end)
        return State(text: "\(state.text[..<after])\(new)\(state.text[after...])", selection: (caret + new.count)..<(caret + new.count))
    }
}

nonisolated extension MarkdownEditing.State {
    init?(text: String, nsSelection: NSRange) {
        guard let range = Range(nsSelection, in: text) else { return nil }
        let start = text.distance(from: text.startIndex, to: range.lowerBound)
        self.init(text: text, selection: start..<(start + text.distance(from: range.lowerBound, to: range.upperBound)))
    }

    var nsSelection: NSRange {
        let start = text.index(text.startIndex, offsetBy: selection.lowerBound)
        return NSRange(start..<text.index(start, offsetBy: selection.count), in: text)
    }
}
