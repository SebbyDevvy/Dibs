import SwiftUI

extension View {
    /// Lets a card be dragged to another place. Inside the app that moves it, so the pointer doesn't promise a copy.
    /// iOS before 27 can't say so, and shows a plus there.
    @ViewBuilder func cardDrag(_ id: String) -> some View {
        if #available(iOS 27, *) {
            draggable(id)
                .dragConfiguration(DragConfiguration(operationsWithinApp: .init(allowMove: true), operationsOutsideApp: .init()))
                #if os(macOS)
                .onDragSessionUpdated { session in
                    switch session.phase {
                    case .initial, .active: holdCard()
                    default: NSCursor.arrow.set()
                    }
                }
                #endif
        } else {
            draggable(id)
        }
    }

    /// The look of a button that is a card. On a Mac the pointer holds the card from the moment it's pressed.
    func cardButton() -> some View {
        #if os(macOS)
        buttonStyle(HeldCardStyle())
        #else
        buttonStyle(.plain)
        #endif
    }

    /// Goes with a drop destination for cards.
    @ViewBuilder func cardDrop(isAllowed: Bool) -> some View {
        if #available(iOS 27, *) {
            dropConfiguration { _ in
                #if os(macOS)
                if isAllowed { holdCard() }
                #endif
                return DropConfiguration(operation: isAllowed ? .move : .forbidden)
            }
        } else {
            self
        }
    }
}

#if os(macOS)
/// Shows a closed hand. The system goes back to an arrow as a drag moves, so this is called on each update.
private func holdCard() { NSCursor.closedHand.set() }

private struct HeldCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .pointerStyle(configuration.isPressed ? .grabActive : nil)
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed {
                    holdCard()
                } else if NSEvent.pressedMouseButtons & 1 == 0 {
                    // With the button still down, the press has turned into a drag, which keeps the hand.
                    NSCursor.arrow.set()
                }
            }
    }
}
#endif
