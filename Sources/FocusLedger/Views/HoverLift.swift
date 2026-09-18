import SwiftUI

extension View {
    /// Slightly lifts the view under the cursor, a quiet affordance for cards.
    func hoverLift() -> some View {
        modifier(HoverLift())
    }
}

private struct HoverLift: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering ? 1.015 : 1)
            .animation(.snappy(duration: 0.2), value: hovering)
            .onHover { hovering = $0 }
    }
}
