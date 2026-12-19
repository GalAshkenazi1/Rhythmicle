import SwiftUI

/// The flat card that tiles, lanes and boxes lie on.
struct PanelStyle: ViewModifier {
    var isSelected = false
    /// Nil for the quiet border.
    var border: Color?
    var isDashed = false
    var radius: CGFloat = 16

    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        let color = border ?? (contrast == .increased ? Theme.muted : Theme.line)
        content
            .background(isSelected ? Theme.panel : Theme.ground.opacity(0.6), in: shape)
            .overlay {
                shape.strokeBorder(color, style: StrokeStyle(lineWidth: border == nil ? 1 : 2, dash: isDashed ? [6, 4] : []))
            }
            .contentShape(shape)
    }
}

/// Reacts to a press at once, and leaves the look to the label. Faint while disabled.
struct PressStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.7 : 1)
    }
}

/// A square icon button of the smallest size a finger can hit.
struct IconButton: View {
    var title: String
    var systemImage: String
    var action: () -> Void

    init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        (self.title, self.systemImage, self.action) = (title, systemImage, action)
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(minWidth: Theme.hitSize, minHeight: Theme.hitSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(title)
    }
}

/// The check mark of the mock-ups. Not the system's switch: within a scroll view that misses some quick taps on iPadOS 26.3.
struct CheckToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6), isOn = configuration.isOn
        return Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                configuration.label
                Spacer(minLength: 0)
                Text(isOn ? "On" : "Off").foregroundStyle(Theme.muted)
                shape.fill(isOn ? Theme.color(for: .closedHat) : .clear)
                    .strokeBorder(isOn ? .clear : Theme.muted, lineWidth: 2)
                    .overlay { if isOn { Image(systemName: "checkmark").bold().foregroundStyle(Theme.ground) } }
                    .frame(width: 28, height: 28)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge) // A larger check mark would not fit.
            }
            .frame(minHeight: Theme.hitSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isToggle)
        .accessibilityLabel { _ in configuration.label }
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAction { configuration.isOn.toggle() }
    }
}
