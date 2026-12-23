import Foundation

/// GitHub-flavored Markdown as a list of blocks, ready to draw.
///
/// Foundation does the parsing. This turns its flat result into blocks and adds what GitHub adds on top:
/// checklists, alerts, HTML images, and links for issues, people and bare addresses.
nonisolated struct MarkdownDocument: Equatable, Sendable {
    enum Alert: String, Sendable { case note, tip, important, warning, caution }
    enum Alignment: Sendable { case leading, center, trailing }

    struct Item: Equatable, Sendable {
        var ordinal: Int?
        var isChecked: Bool?
        /// Which checkbox this is, counting from the top of the document.
        var taskIndex: Int?
        var blocks: [Block]
    }

    indirect enum Block: Equatable, Sendable {
        case paragraph(AttributedString)
        case heading(Int, AttributedString)
        case image(URL, String)
        case code(String, language: String?)
        case quote([Block], Alert?)
        case list([Item])
        case table(header: [AttributedString], rows: [[AttributedString]], alignments: [Alignment])
        case rule
    }

    var blocks: [Block] = []
    var taskCount = 0

    /// - Parameter repository: "owner/name", so `#12` can link to the right issue.
    init(_ source: String, repository: String? = nil) {
        let cleaned = MarkdownSource.clean(source)
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false, interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard let parsed = try? AttributedString(markdown: cleaned, options: options) else {
            blocks = [.paragraph(AttributedString(source))]
            return
        }
        let root = Node(kind: nil, identity: -1)
        for run in parsed.runs {
            root.add(AttributedString(parsed[run.range]), path: run.presentationIntent?.components.reversed() ?? [])
        }
        var builder = Builder(repository: repository)
        blocks = builder.blocks(root.children)
        taskCount = builder.taskCount
    }

    private final class Node {
        let kind: PresentationIntent.Kind?
        let identity: Int
        var children: [Node] = []
        var text = AttributedString()

        init(kind: PresentationIntent.Kind?, identity: Int) {
            self.kind = kind
            self.identity = identity
        }

        func add(_ text: AttributedString, path: [PresentationIntent.IntentType]) {
            guard let next = path.first else {
                self.text += text
                return
            }
            let child: Node
            if let last = children.last, last.identity == next.identity {
                child = last
            } else {
                child = Node(kind: next.kind, identity: next.identity)
                children.append(child)
            }
            child.add(text, path: Array(path.dropFirst()))
        }
    }

    private struct Builder {
        var repository: String?
        var taskCount = 0

        mutating func blocks(_ nodes: [Node]) -> [Block] {
            nodes.flatMap { block($0) }
        }

        private mutating func block(_ node: Node) -> [Block] {
            switch node.kind {
            case .header(let level): return [.heading(level, inline(node.text))]
            case .codeBlock(let language):
                var code = String(node.text.characters)
                if code.hasSuffix("\n") { code.removeLast() }
                return [.code(code, language: language)]
            case .thematicBreak: return [.rule]
            case .blockQuote: return [quote(node)]
            case .orderedList, .unorderedList:
                let isOrdered = node.kind == .orderedList
                return [.list(node.children.map { item($0, isOrdered: isOrdered) })]
            case .table(let columns): return [table(node, columns)]
            default:
                return paragraph(node.text) + blocks(node.children)
            }
        }

        private mutating func item(_ node: Node, isOrdered: Bool) -> Item {
            var ordinal: Int?
            if isOrdered, case .listItem(let number) = node.kind { ordinal = number }
            var checked: Bool?
            var index: Int?
            if let first = node.children.first(where: { $0.kind == .paragraph }) {
                let start = String(first.text.characters.prefix(4))
                if let mark = ["[ ] ": false, "[x] ": true, "[X] ": true][start] {
                    checked = mark
                    index = taskCount
                    taskCount += 1
                    first.text.removeSubrange(first.text.startIndex..<first.text.index(first.text.startIndex, offsetByCharacters: 4))
                }
            }
            return Item(ordinal: ordinal, isChecked: checked, taskIndex: index, blocks: paragraph(node.text) + blocks(node.children))
        }

        private mutating func quote(_ node: Node) -> Block {
            var alert: Alert?
            if let first = node.children.first {
                let text = String(first.text.characters)
                if text.hasPrefix("[!"), let end = text.firstIndex(of: "]"),
                   let found = Alert(rawValue: text[text.index(text.startIndex, offsetBy: 2)..<end].lowercased()) {
                    alert = found
                    var length = text.distance(from: text.startIndex, to: end) + 1
                    if text.count > length { length += 1 }
                    first.text.removeSubrange(first.text.startIndex..<first.text.index(first.text.startIndex, offsetByCharacters: length))
                }
            }
            return .quote(blocks(node.children), alert)
        }

        private func table(_ node: Node, _ columns: [PresentationIntent.TableColumn]) -> Block {
            var header: [AttributedString] = []
            var rows: [[AttributedString]] = []
            for row in node.children {
                // Empty cells have no text, so they're missing and have to be put back.
                var cells = Array(repeating: AttributedString(), count: columns.count)
                for cell in row.children {
                    if case .tableCell(let column) = cell.kind, cells.indices.contains(column) { cells[column] = inline(cell.text) }
                }
                if row.kind == .tableHeaderRow { header = cells } else { rows.append(cells) }
            }
            let alignments = columns.map { column -> Alignment in
                switch column.alignment {
                case .center: .center
                case .right: .trailing
                default: .leading
                }
            }
            return .table(header: header, rows: rows, alignments: alignments)
        }

        /// Images sit on their own line, with the text around them split in two.
        private func paragraph(_ text: AttributedString) -> [Block] {
            var blocks: [Block] = []
            var pending = AttributedString()
            func flush() {
                let shown = inline(pending)
                if !shown.characters.allSatisfy(\.isWhitespace) { blocks.append(.paragraph(shown)) }
                pending = AttributedString()
            }
            for run in text.runs {
                if let url = run.imageURL {
                    flush()
                    blocks.append(.image(url, String(text[run.range].characters)))
                } else {
                    pending += AttributedString(text[run.range])
                }
            }
            flush()
            return blocks
        }

        private func inline(_ text: AttributedString) -> AttributedString {
            var result = AttributedString()
            for run in text.runs {
                var piece = AttributedString(text[run.range])
                piece.presentationIntent = nil
                let intent = run.inlinePresentationIntent ?? []
                if intent.contains(.inlineHTML) || intent.contains(.blockHTML) {
                    piece = AttributedString(MarkdownSource.withoutTags(String(piece.characters)))
                } else if intent.contains(.softBreak) || intent.contains(.lineBreak) {
                    // GitHub keeps the line breaks people type in issues.
                    piece = AttributedString("\n")
                } else if !intent.contains(.code), run.link == nil {
                    piece = linked(piece)
                }
                result += piece
            }
            while result.characters.last?.isWhitespace == true { result.characters.removeLast() }
            while result.characters.first?.isWhitespace == true { result.characters.removeFirst() }
            return result
        }

        private func linked(_ text: AttributedString) -> AttributedString {
            var result = text
            let plain = String(text.characters)
            func add(_ range: Range<String.Index>, _ address: String) {
                guard let url = URL(string: address) else { return }
                let start = result.index(result.startIndex, offsetByCharacters: plain.distance(from: plain.startIndex, to: range.lowerBound))
                let end = result.index(start, offsetByCharacters: plain.distance(from: range.lowerBound, to: range.upperBound))
                if result[start..<end].link == nil { result[start..<end].link = url }
            }
            for match in plain.matches(of: /https?:\/\/[^\s<>"]+[^\s<>".,;:!?)\]]/) { add(match.range, String(match.output)) }
            for match in plain.matches(of: /(?<repo>[\w.\-]+\/[\w.\-]+)#(?<number>\d+)\b/) {
                add(match.range, "https://github.com/\(match.repo)/issues/\(match.number)")
            }
            if let repository {
                for match in plain.matches(of: /(?:^|[\s(\[,])(?<reference>#(?<number>\d+))\b/) {
                    add(match.reference.startIndex..<match.reference.endIndex, "https://github.com/\(repository)/issues/\(match.number)")
                }
            }
            for match in plain.matches(of: /(?:^|[\s(\[,])(?<mention>@(?<login>[A-Za-z\d](?:[A-Za-z\d]|-(?=[A-Za-z\d])){0,38}))/) {
                add(match.mention.startIndex..<match.mention.endIndex, "https://github.com/\(match.login)")
            }
            return result
        }
    }
}

/// Works on Markdown as typed.
nonisolated enum MarkdownSource {
    /// Calls `change` for each line outside a code block, and keeps the rest as is.
    private static func mapLines(_ source: String, _ change: (String) -> String) -> String {
        var fence: String?
        return source.replacing("\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map { line in
            let line = String(line)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if trimmed.hasPrefix(open), trimmed.allSatisfy({ $0 == open.first }) { fence = nil }
                return line
            }
            for mark in ["```", "~~~"] where trimmed.hasPrefix(mark) {
                fence = String(trimmed.prefix { $0 == mark.first })
                return line
            }
            return change(line)
        }.joined(separator: "\n")
    }

    /// Removes what GitHub hides and rewrites the HTML people commonly paste as Markdown.
    static func clean(_ source: String) -> String {
        var isInComment = false
        return mapLines(source) { line in
            var line = line
            if isInComment {
                guard let end = line.firstRange(of: "-->") else { return "" }
                line = String(line[end.upperBound...])
                isInComment = false
            }
            line = line.replacing(/<!--.*?-->/, with: "")
            if let start = line.firstRange(of: "<!--"), !line.contains("`") {
                line = String(line[..<start.lowerBound])
                isInComment = true
            }
            guard line.contains("<") else { return line }
            line = line.replacing(/<img\s[^>]*>/.ignoresCase()) { match in
                let tag = String(match.output)
                guard let source = attribute("src", in: tag) else { return "" }
                return "![\(attribute("alt", in: tag) ?? "Image")](<\(source)>)"
            }
            line = line.replacing(/<br\s*\/?>/.ignoresCase(), with: "  \n")
            line = line.replacing(/<summary>(.*?)<\/summary>/.ignoresCase()) { "\n**\($0.output.1.trimmingCharacters(in: .whitespaces))**\n" }
            line = line.replacing(/<\/?(details|summary|p|div|center)(\s[^>]*)?>/.ignoresCase(), with: "")
            return line
        }
    }

    static func withoutTags(_ html: String) -> String { html.replacing(/<[^>]*>/, with: "") }

    private static func attribute(_ name: String, in tag: String) -> String? {
        guard let regex = try? Regex("\\s\(name)\\s*=\\s*[\"']([^\"']*)[\"']", as: (Substring, Substring).self).ignoresCase() else { return nil }
        return tag.firstMatch(of: regex).map { String($0.output.1) }
    }

    /// Checks or unchecks a checkbox, counting from the top. Returns nil when the source doesn't line up with
    /// what was drawn, so the wrong box is never changed.
    static func toggleTask(_ index: Int, of count: Int, in source: String) -> String? {
        var found = 0
        // Comments hide checkboxes from the page but not from this count, so the totals won't match.
        let result = mapLines(source) { line in
            guard let match = line.firstMatch(of: /^(?:[\s>]*)(?:[-*+]|\d+[.)])\s+(?<box>\[(?<mark>[ xX])\])\s/) else { return line }
            defer { found += 1 }
            guard found == index else { return line }
            return line.replacingCharacters(in: match.box.startIndex..<match.box.endIndex, with: match.mark == " " ? "[x]" : "[ ]")
        }
        return found == count ? result : nil
    }

    /// Finds addresses that work for images only signed-in people can see. GitHub puts a signed copy of
    /// each one in its own rendering of the text.
    static func signedImages(in html: String) -> [String: URL] {
        var images: [String: URL] = [:]
        for match in html.matches(of: /src="(https:\/\/private-user-images\.githubusercontent\.com\/[^"]+)"/) {
            let address = String(match.output.1).replacing("&amp;", with: "&")
            guard let url = URL(string: address), let id = address.firstMatch(of: /[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}/) else { continue }
            images[String(id.output)] = url
        }
        return images
    }

    static func resolve(_ url: URL, with signed: [String: URL]) -> URL { signed[url.lastPathComponent] ?? url }
}
