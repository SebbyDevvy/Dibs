/// The card the arrow keys are on. It names the group too, because a card can be in several, such as one per label.
nonisolated struct CardCursor: Hashable, Sendable {
    enum Direction: Sendable { case up, down, left, right }

    var groupID: String
    var cardID: String

    /// Where an arrow key leads, or nil when there are no cards.
    /// - Parameter sideBySide: Groups are columns, as on a board. Otherwise they follow each other, as in a table.
    static func move(_ cursor: CardCursor?, _ direction: Direction, in groups: [CardGroup], sideBySide: Bool) -> CardCursor? {
        let groups = groups.filter { !$0.cards.isEmpty }
        guard let (group, row) = place(of: cursor, in: groups) else {
            return groups.first.map { CardCursor(groupID: $0.id, cardID: $0.cards[0].id) }
        }
        var (nextGroup, nextRow) = (group, row)
        switch (direction, sideBySide) {
        case (.up, _): nextRow -= 1
        case (.down, _): nextRow += 1
        case (.left, true): nextGroup -= 1
        case (.right, true): nextGroup += 1
        case (.left, false), (.right, false): break
        }
        if !sideBySide, nextRow < 0, group > 0 {
            nextGroup -= 1
            nextRow = groups[nextGroup].cards.count - 1
        } else if !sideBySide, nextRow >= groups[group].cards.count, group + 1 < groups.count {
            nextGroup += 1
            nextRow = 0
        }
        let found = groups[min(max(nextGroup, 0), groups.count - 1)]
        return CardCursor(groupID: found.id, cardID: found.cards[min(max(nextRow, 0), found.cards.count - 1)].id)
    }

    /// Follows the card when it has moved to another group.
    private static func place(of cursor: CardCursor?, in groups: [CardGroup]) -> (group: Int, row: Int)? {
        guard let cursor else { return nil }
        let candidates = groups.indices.sorted { a, _ in groups[a].id == cursor.groupID }
        for index in candidates {
            if let row = groups[index].cards.firstIndex(where: { $0.id == cursor.cardID }) { return (index, row) }
        }
        return nil
    }
}
