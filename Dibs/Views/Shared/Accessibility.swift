import SwiftUI

extension View {
    /// Makes a small button easy to hit. A finger needs 44 points. A pointer is precise, so the Mac stays compact.
    func tapArea() -> some View {
        #if os(macOS)
        let side: CGFloat = 30
        #else
        let side: CGFloat = 44
        #endif
        return frame(width: side, height: side).contentShape(.rect)
    }
}

extension Animation {
    /// Nothing when Reduce Motion is on, so things move at once.
    func unless(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : self }
}
