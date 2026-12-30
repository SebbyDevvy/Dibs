import SwiftUI
import Testing
@testable import Dibs

@MainActor struct AccessibilityTests {
    @Test func reduceMotionRemovesAnimations() {
        #expect(Animation.snappy.unless(true) == nil)
        #expect(Animation.snappy.unless(false) == .snappy)
    }
}
