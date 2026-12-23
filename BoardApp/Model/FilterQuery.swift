import Foundation

/// Reads GitHub's project filter language, so views saved on GitHub show the same cards here.
///
/// Examples: `status:Backlog -label:not_ready (type:Feature or type:Bug)`, `iteration:@current`,
/// `has:assignee`, `no:iteration`, `effort:>=3`, `updated:>2026-12-01`, or plain words from a title.
nonisolated struct FilterQuery: Equatable, Sendable {
    indirect enum Expression: Equatable, Sendable {
        case all([Expression])
        case any([Expression])
        case not(Expression)
        case qualifier(String, [String])
        case text(String)
    }

    /// Facts a filter can depend on besides the card.
    struct Context: Sendable {
        var project: Project
        var today: CalendarDay
        var viewer: String?
    }

    var expression: Expression

    init(_ source: String) {
        var parser = Parser(tokens: Self.tokenize(source))
        expression = parser.parse()
    }

    func matches(_ card: Card, _ context: Context) -> Bool { Self.evaluate(expression, card, context) }

    // MARK: Reading

    private enum Token: Equatable { case open, close, and, or, term(String, negated: Bool) }

    private static func tokenize(_ source: String) -> [Token] {
        var tokens: [Token] = []
        var word = ""
        var isQuoted = false
        var hadQuotes = false

        func endWord() {
            defer { word = ""; hadQuotes = false }
            guard !word.isEmpty else { return }
            if !hadQuotes, word.uppercased() == "AND" { tokens.append(.and); return }
            if !hadQuotes, word.uppercased() == "OR" { tokens.append(.or); return }
            if word.hasPrefix("-"), word.count > 1 {
                tokens.append(.term(String(word.dropFirst()), negated: true))
            } else {
                tokens.append(.term(word, negated: false))
            }
        }

        for character in source {
            switch character {
            case "\"":
                isQuoted.toggle()
                hadQuotes = true
                word.append(character)
            case _ where isQuoted: word.append(character)
            case "(": endWord(); tokens.append(.open)
            case ")": endWord(); tokens.append(.close)
            case _ where character.isWhitespace: endWord()
            default: word.append(character)
            }
        }
        endWord()
        return tokens
    }

    private struct Parser {
        var tokens: [Token]
        var index = 0

        init(tokens: [Token]) { self.tokens = tokens }

        mutating func parse() -> Expression {
            var parts: [Expression] = []
            while index < tokens.count {
                parts.append(parseAny())
                // A stray ")" shouldn't hide the rest of the filter.
                if index < tokens.count, tokens[index] == .close { index += 1 }
            }
            return parts.count == 1 ? parts[0] : .all(parts)
        }

        private mutating func parseAny() -> Expression {
            var parts = [parseAll()]
            while index < tokens.count, tokens[index] == .or {
                index += 1
                parts.append(parseAll())
            }
            return parts.count == 1 ? parts[0] : .any(parts)
        }

        private mutating func parseAll() -> Expression {
            var parts: [Expression] = []
            loop: while index < tokens.count {
                switch tokens[index] {
                case .or, .close: break loop
                case .and: index += 1
                case .open:
                    index += 1
                    parts.append(parseAny())
                    if index < tokens.count, tokens[index] == .close { index += 1 }
                case .term(let text, let negated):
                    index += 1
                    let term = Self.term(text)
                    parts.append(negated ? .not(term) : term)
                }
            }
            return parts.count == 1 ? parts[0] : .all(parts)
        }

        private static func term(_ text: String) -> Expression {
            guard let colon = text.firstIndex(of: ":"), colon != text.startIndex, !text.hasPrefix("\"") else {
                return .text(text.replacing("\"", with: ""))
            }
            let name = text[..<colon].lowercased()
            return .qualifier(name, values(String(text[text.index(after: colon)...])))
        }

        /// Splits `a,"b, c"` into `a` and `b, c`.
        private static func values(_ text: String) -> [String] {
            var values: [String] = []
            var value = ""
            var isQuoted = false
            for character in text {
                switch character {
                case "\"": isQuoted.toggle()
                case "," where !isQuoted:
                    values.append(value)
                    value = ""
                default: value.append(character)
                }
            }
            values.append(value)
            return values.filter { !$0.isEmpty }
        }
    }

    // MARK: Matching

    private static func evaluate(_ expression: Expression, _ card: Card, _ context: Context) -> Bool {
        switch expression {
        case .all(let parts): parts.allSatisfy { evaluate($0, card, context) }
        case .any(let parts): parts.contains { evaluate($0, card, context) }
        case .not(let part): !evaluate(part, card, context)
        case .text(let text): matchesText(text, card)
        // Half-typed, like "status:". Showing nothing would make the board blink while typing.
        case .qualifier(_, let values) where values.isEmpty: true
        case .qualifier(let name, let values): matches(name, values, card, context)
        }
    }

    private static func matchesText(_ text: String, _ card: Card) -> Bool {
        if let number = card.number {
            if text == "#\(number)" || text == "\(number)" { return true }
        }
        return card.title.localizedStandardContains(text)
    }

    private static func matches(_ name: String, _ values: [String], _ card: Card, _ context: Context) -> Bool {
        switch name {
        case "is": return values.contains { matchesIs($0.lowercased(), card) }
        case "has": return values.contains { hasValue($0, card, context) }
        case "no": return values.contains { !hasValue($0, card, context) }
        case "title": return values.contains { card.title.localizedStandardContains($0) }
        case "reason":
            return values.contains { value in
                switch value.lowercased() {
                case "completed": card.state == .completed
                case "not planned": card.state == .notPlanned
                default: false
                }
            }
        case "assignee", "assignees":
            return values.contains { value in
                let login = value == "@me" ? context.viewer ?? value : value
                return card.assignees.contains { wildcard(login, matches: $0.login) }
            }
        case "label", "labels": return values.contains { value in card.labels.contains { wildcard(value, matches: $0.name) } }
        case "type": return values.contains { wildcard($0, matches: card.type?.name ?? "") }
        case "repo", "repository":
            return values.contains { wildcard($0, matches: card.repository ?? "") || wildcard($0, matches: card.shortRepository ?? "") }
        case "milestone": return values.contains { wildcard($0, matches: card.milestone ?? "") }
        case "parent-issue", "parent":
            return values.contains { value in
                guard let parent = card.parent else { return false }
                return value == "*" || value == "#\(parent.number)" || value.hasSuffix("#\(parent.number)") || wildcard(value, matches: parent.title)
            }
        case "updated": return values.contains { matchesDay($0, card.updated.map { CalendarDay($0) }, context) }
        case "created": return values.contains { matchesDay($0, card.created.map { CalendarDay($0) }, context) }
        case "closed": return values.contains { matchesDay($0, card.closed.map { CalendarDay($0) }, context) }
        default:
            // Unknown words match nothing, so a typo is noticed instead of ignored.
            guard let field = context.project.field(named: name) else { return false }
            return values.contains { matches(field, $0, card, context) }
        }
    }

    private static func matchesIs(_ value: String, _ card: Card) -> Bool {
        switch value {
        case "open": card.isOpen
        case "closed": !card.isOpen
        case "merged": card.state == .merged
        case "issue": card.kind == .issue
        case "pr", "pull-request": card.kind == .pullRequest
        case "draft": card.kind == .draft
        default: false
        }
    }

    private static func matches(_ field: Field, _ value: String, _ card: Card, _ context: Context) -> Bool {
        switch field.kind {
        case .singleSelect:
            return wildcard(value, matches: card.option(in: field)?.name ?? "")
        case .iteration(let iterations):
            guard let iteration = card.iteration(in: field) else { return false }
            return matchesIteration(value, iteration, iterations, context.today)
        case .number:
            guard let number = card.number(in: field) else { return false }
            return compare(value, number) { Double($0) }
        case .date:
            return matchesDay(value, card.date(in: field), context)
        case .text:
            guard case .text(let text) = card.values[field.id] else { return false }
            return wildcard(value, matches: text)
        default:
            return false
        }
    }

    private static func matchesIteration(_ value: String, _ iteration: Iteration, _ all: [Iteration], _ today: CalendarDay) -> Bool {
        let (operation, name) = splitOperator(value)
        let target: Iteration? = switch name.lowercased() {
        case "@current": all.current(on: today)
        case "@next": all.next(after: today)
        case "@previous": all.previous(before: today)
        default: all.first { $0.title.caseInsensitiveCompare(name) == .orderedSame }
        }
        guard let target else { return operation == .equal && wildcard(name, matches: iteration.title) }
        return operation.holds(iteration.start, target.start)
    }

    private static func matchesDay(_ value: String, _ day: CalendarDay?, _ context: Context) -> Bool {
        guard let day else { return false }
        return compare(value, day) { text in
            guard text.lowercased().hasPrefix("@today") else { return CalendarDay(text) }
            // "@today", "@today-7d", "@today+2w"
            let rest = text.dropFirst(6).lowercased()
            guard !rest.isEmpty else { return context.today }
            guard let unit = rest.last, let count = Int(rest.dropLast()) else { return nil }
            return context.today.adding(days: count * (unit == "w" ? 7 : unit == "m" ? 30 : 1))
        }
    }

    private static func hasValue(_ name: String, _ card: Card, _ context: Context) -> Bool {
        switch name.lowercased() {
        case "assignee", "assignees": !card.assignees.isEmpty
        case "label", "labels": !card.labels.isEmpty
        case "type": card.type != nil
        case "milestone": card.milestone != nil
        case "parent-issue", "parent": card.parent != nil
        case "sub-issues", "sub-issues-progress": card.subIssues > 0
        case "linked-pull-requests": !card.pullRequests.isEmpty
        default: context.project.field(named: name).map { card.values[$0.id] != nil } ?? false
        }
    }

    private enum Operator {
        case equal, less, lessOrEqual, greater, greaterOrEqual

        func holds<Value: Comparable>(_ a: Value, _ b: Value) -> Bool {
            switch self {
            case .equal: a == b
            case .less: a < b
            case .lessOrEqual: a <= b
            case .greater: a > b
            case .greaterOrEqual: a >= b
            }
        }
    }

    private static func splitOperator(_ text: String) -> (Operator, String) {
        for (symbol, operation) in [(">=", Operator.greaterOrEqual), ("<=", .lessOrEqual), (">", .greater), ("<", .less)]
        where text.hasPrefix(symbol) {
            return (operation, String(text.dropFirst(symbol.count)))
        }
        return (.equal, text)
    }

    /// Handles `5`, `>=5` and ranges like `1..5`, `5..*`.
    private static func compare<Value: Comparable>(_ text: String, _ value: Value, read: (String) -> Value?) -> Bool {
        if let range = text.firstRange(of: "..") {
            let (low, high) = (String(text[..<range.lowerBound]), String(text[range.upperBound...]))
            guard low == "*" || read(low) != nil, high == "*" || read(high) != nil else { return false }
            return (read(low).map { value >= $0 } ?? true) && (read(high).map { value <= $0 } ?? true)
        }
        let (operation, rest) = splitOperator(text)
        guard let target = read(rest) else { return false }
        return operation.holds(value, target)
    }

    /// Compares names ignoring case, with `*` standing for anything.
    private static func wildcard(_ pattern: String, matches text: String) -> Bool {
        guard pattern.contains("*") else { return pattern.caseInsensitiveCompare(text) == .orderedSame }
        guard !text.isEmpty else { return false }
        let pieces = pattern.lowercased().split(separator: "*", omittingEmptySubsequences: false).map(String.init)
        var rest = Substring(text.lowercased())
        guard let first = pieces.first, let last = pieces.last, rest.hasPrefix(first) else { return false }
        rest = rest.dropFirst(first.count)
        for piece in pieces.dropFirst().dropLast() where !piece.isEmpty {
            guard let found = rest.firstRange(of: piece) else { return false }
            rest = rest[found.upperBound...]
        }
        return rest.hasSuffix(last)
    }

    /// Quotes a value when it holds something the language treats specially.
    static func quoted(_ value: String) -> String {
        value.contains { $0.isWhitespace || ",():\"".contains($0) } ? "\"\(value.replacing("\"", with: ""))\"" : value
    }
}
