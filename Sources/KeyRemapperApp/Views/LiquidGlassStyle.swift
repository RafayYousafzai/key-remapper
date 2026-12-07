import SwiftUI
import AppKit
import KeyRemapperCore

// MARK: - Minimal Sound-Panel Frosted Glass System

struct FrostedCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var fillOpacity: Double = 0.065
    var strokeOpacity: Double = 0.10

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.white.opacity(fillOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(strokeOpacity), lineWidth: 1)
            )
    }
}

extension View {
    func frostedGlassCard(
        cornerRadius: CGFloat = 20,
        fillOpacity: Double = 0.065,
        strokeOpacity: Double = 0.10
    ) -> some View {
        modifier(FrostedCardModifier(
            cornerRadius: cornerRadius,
            fillOpacity: fillOpacity,
            strokeOpacity: strokeOpacity
        ))
    }
}

/// Sleek monochrome pill switch matching the top menu bar Sound-style panel (no clunky AppKit NSSwitch).
struct MinimalPillSwitch: View {
    let isOn: Bool
    var width: CGFloat = 38
    var height: CGFloat = 21
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(.white.opacity(isOn ? 0.92 : 0.14))
                    .frame(width: width, height: height)

                Circle()
                    .fill(isOn ? Color(white: 0.12) : Color.white.opacity(0.62))
                    .frame(width: height - 4, height: height - 4)
                    .padding(.horizontal, 2)
            }
            .animation(.snappy(duration: 0.18), value: isOn)
        }
        .buttonStyle(.plain)
    }
}

/// Tactile frosted keycap badge for input triggers and output shortcuts.
struct MinimalKeycap: View {
    let text: String
    var icon: String? = nil
    var appIconPath: String? = nil
    var prominent: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            if let path = appIconPath,
               !path.isEmpty,
               FileManager.default.fileExists(atPath: path) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 16, height: 16)
            } else if let icon {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
            }

            Text(text)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(prominent ? 0.96 : 0.88))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white.opacity(prominent ? 0.14 : 0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.white.opacity(prominent ? 0.18 : 0.11), lineWidth: 1)
        )
    }
}

/// Clean frosted capsule action button.
struct GlassPillButtonStyle: ButtonStyle {
    var prominent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(prominent ? Color(white: 0.10) : Color.white.opacity(0.90))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                Capsule(style: .continuous)
                    .fill(prominent
                          ? Color.white.opacity(configuration.isPressed ? 0.78 : 0.94)
                          : Color.white.opacity(configuration.isPressed ? 0.20 : 0.11))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(.white.opacity(prominent ? 0.0 : 0.14), lineWidth: 1)
            )
    }
}

extension TriggerInput {
    var subtleIconName: String? {
        switch self {
        case .key: return nil
        case .mouseButton: return "computermouse.fill"
        case .scrollWheel: return "arrow.up.and.down"
        }
    }
}

extension MappingAction {
    /// Clean, concise label for the right side of `[Trigger] → [Target]` without redundant prose.
    var conciseTargetDisplay: (text: String, icon: String?, appPath: String?) {
        switch self {
        case .remapKey:
            return (summary, nil, nil)
        case .remapMouseButton:
            return (summary, "computermouse.fill", nil)
        case .launchApp(let path, let name):
            let clean = name.isEmpty ? "Open App" : name
            return (clean, "app.fill", path)
        case .openURLOrFile(let target):
            if let url = URL(string: target), let host = url.host, !host.isEmpty {
                return (host.replacingOccurrences(of: "www.", with: ""), "safari", nil)
            }
            let last = (target as NSString).lastPathComponent
            return (last.isEmpty ? target : last, "folder", nil)
        case .typeText(let text):
            let oneLine = text.replacingOccurrences(of: "\n", with: " ")
            let clipped = oneLine.count > 22 ? String(oneLine.prefix(22)) + "…" : oneLine
            return ("“\(clipped)”", "text.cursor", nil)
        case .keyMacro(let steps):
            let preview = steps.prefix(3).map(\.displayString).joined(separator: " ")
            return (steps.count > 3 ? "\(preview) +\(steps.count - 3)" : preview, "bolt.fill", nil)
        case .runShellCommand(let cmd):
            let first = cmd.trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .newlines).first ?? "Script"
            let clipped = first.count > 24 ? String(first.prefix(24)) + "…" : first
            return (clipped, "terminal", nil)
        }
    }
}
