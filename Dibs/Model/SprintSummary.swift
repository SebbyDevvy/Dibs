import Foundation

/// How far along an iteration is. Pull requests don't count, because the issue they close already does.
nonisolated struct SprintSummary: Equatable, Sendable {
    var cards = 0
    var cardsDone = 0
    var points = 0.0
    var pointsDone = 0.0

    init(_ cards: [Card], estimate: Field?) {
        for card in cards where card.kind != .pullRequest {
            let size = card.number(in: estimate) ?? 0
            self.cards += 1
            points += size
            if !card.isOpen {
                cardsDone += 1
                pointsDone += size
            }
        }
    }

    /// By points when there are any, otherwise by the number of cards.
    var progress: Double {
        if points > 0 { return pointsDone / points }
        return cards > 0 ? Double(cardsDone) / Double(cards) : 0
    }
}
