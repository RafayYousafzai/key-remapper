import SwiftUI

/// Adaptive (light/dark) styles for the menu bar panel, shared with ClipBar, PulseBar and RecBar:
/// neutral `primary`-based fills on top of Liquid Glass, no tinted backgrounds.
enum PanelStyle {
    static func title(_ size: CGFloat = 13) -> Font { .system(size: size, weight: .semibold) }
    static func body(_ size: CGFloat = 12) -> Font { .system(size: size, weight: .medium) }
    static func caption(_ size: CGFloat = 10.5) -> Font { .system(size: size, weight: .medium) }
}

struct PanelCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(scheme == .dark ? 0.065 : 0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.10 : 0.07), lineWidth: 1)
            )
    }
}

extension View {
    func panelCard(cornerRadius: CGFloat = 14) -> some View {
        modifier(PanelCardModifier(cornerRadius: cornerRadius))
    }
}

struct PanelPillSwitch: View {
    let isOn: Bool
    var width: CGFloat = 32
    var height: CGFloat = 18
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(isOn ? 0.88 : 0.14))
                    .frame(width: width, height: height)
                Circle()
                    .fill(isOn ? Color(nsColor: .windowBackgroundColor) : Color.primary.opacity(0.55))
                    .frame(width: height - 4, height: height - 4)
                    .padding(.horizontal, 2)
            }
            .animation(.snappy(duration: 0.18), value: isOn)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct PanelIconButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var size: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint ?? Color.primary.opacity(0.85))
            .frame(width: size, height: size)
            .background(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.18 : 0.08)))
            .contentShape(Circle())
    }
}

struct PanelPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PanelStyle.caption(11))
            .foregroundStyle(Color.primary.opacity(0.9))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule(style: .continuous).fill(Color.primary.opacity(configuration.isPressed ? 0.18 : 0.09)))
            .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75))
            .contentShape(Capsule())
    }
}
