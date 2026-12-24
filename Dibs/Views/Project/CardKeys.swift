import SwiftUI

/// What the keyboard acts on in a project.
enum ProjectFocus: Hashable { case search, cards }

extension View {
    /// Arrow keys move between cards and Return opens one. An open card then follows the arrows.
    func cardKeys(_ store: BoardStore, _ groups: [CardGroup], sideBySide: Bool, focus: FocusState<ProjectFocus?>.Binding) -> some View {
        focusable()
            .focused(focus, equals: .cards)
            .focusEffectDisabled()
            // The cards arrive after the window has settled its focus, so they ask for it.
            .onAppear { if focus.wrappedValue != .search { focus.wrappedValue = .cards } }
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return]) { press in
                // Arrows count as keypad keys, so look only for the keys people hold down.
                guard press.modifiers.isDisjoint(with: [.command, .option, .control, .shift]) else { return .ignored }
                let direction: CardCursor.Direction
                switch press.key {
                case .upArrow: direction = .up
                case .downArrow: direction = .down
                case .leftArrow: direction = .left
                case .rightArrow: direction = .right
                default:
                    guard store.showsCursor, let cursor = store.cursor, store.card(cursor.cardID) != nil else { return .ignored }
                    store.openCardID = cursor.cardID
                    return .handled
                }
                store.moveCursor(direction, in: groups, sideBySide: sideBySide)
                return .handled
            }
    }
}
