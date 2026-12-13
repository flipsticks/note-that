import SwiftUI

/// Small physical-style indicator light: illuminated only while "note that" is actively processing,
/// and completely off once the note has landed on the board.
public struct ProcessingIndicatorLight: View {
    public let isOn: Bool
    public let onColor: Color
    public let offColor: Color
    public let size: CGFloat
    public let hideWhenOff: Bool

    public init(
        isOn: Bool,
        onColor: Color,
        offColor: Color,
        size: CGFloat = 9,
        hideWhenOff: Bool = false
    ) {
        self.isOn = isOn
        self.onColor = onColor
        self.offColor = offColor
        self.size = size
        self.hideWhenOff = hideWhenOff
    }

    public var body: some View {
        Circle()
            .fill(isOn ? onColor : offColor)
            .frame(width: size, height: size)
            .shadow(color: isOn ? onColor.opacity(0.55) : .clear, radius: isOn ? 5 : 0)
            .opacity(hideWhenOff && !isOn ? 0.0 : 1.0)
            .animation(.easeInOut(duration: 0.18), value: isOn)
            .accessibilityLabel(isOn ? "Processing note" : "Idle")
    }
}
