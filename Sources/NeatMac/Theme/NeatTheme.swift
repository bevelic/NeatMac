import NeatMacCore
import SwiftUI

enum NeatTheme {
    // MARK: - Brand & Semantic Colors

    static let brandIndigo = Color(red: 0.31, green: 0.34, blue: 0.96)
    static let brandCyan = Color(red: 0.06, green: 0.68, blue: 0.90)
    static let brandViolet = Color(red: 0.55, green: 0.36, blue: 0.96)
    static let brandEmerald = Color(red: 0.08, green: 0.72, blue: 0.52)
    static let brandAmber = Color(red: 0.95, green: 0.60, blue: 0.12)
    static let brandCoral = Color(red: 0.92, green: 0.26, blue: 0.28)
    static let brandRose = Color(red: 0.94, green: 0.28, blue: 0.48)
    static let brandBlue = Color(red: 0.16, green: 0.50, blue: 0.98)
    static let brandTeal = Color(red: 0.08, green: 0.66, blue: 0.74)

    static let brandGradient = LinearGradient(
        colors: [brandIndigo, brandCyan],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let destructiveGradient = LinearGradient(
        colors: [Color(red: 0.95, green: 0.30, blue: 0.28), Color(red: 0.84, green: 0.16, blue: 0.22)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let warningGradient = LinearGradient(
        colors: [Color(red: 0.98, green: 0.64, blue: 0.16), Color(red: 0.92, green: 0.44, blue: 0.10)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static func accent(for section: SidebarSection) -> Color {
        switch section {
        case .overview: return brandBlue
        case .uninstaller: return brandIndigo
        case .dragDrop: return brandCyan
        case .leftovers: return brandViolet
        case .systemJunk: return brandEmerald
        case .developerCleaner: return Color(red: 0.38, green: 0.34, blue: 0.94)
        case .largeFiles: return brandRose
        case .photoCleaner: return Color(red: 0.92, green: 0.32, blue: 0.68)
        case .spaceExplorer: return brandTeal
        case .duplicates: return Color(red: 0.66, green: 0.34, blue: 0.94)
        case .startupItems: return Color(red: 0.96, green: 0.46, blue: 0.16)
        case .exclusions: return brandAmber
        case .settings: return Color(red: 0.42, green: 0.48, blue: 0.62)
        }
    }

    static func gradient(for section: SidebarSection) -> LinearGradient {
        switch section {
        case .overview:
            return LinearGradient(colors: [brandBlue, brandCyan], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .uninstaller:
            return LinearGradient(colors: [brandIndigo, Color(red: 0.22, green: 0.52, blue: 0.98)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .dragDrop:
            return LinearGradient(colors: [brandCyan, Color(red: 0.10, green: 0.54, blue: 0.96)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .leftovers:
            return LinearGradient(colors: [brandViolet, brandIndigo], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .systemJunk:
            return LinearGradient(colors: [brandEmerald, brandCyan], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .developerCleaner:
            return LinearGradient(colors: [Color(red: 0.38, green: 0.34, blue: 0.94), brandCyan], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .largeFiles:
            return LinearGradient(colors: [brandRose, Color(red: 0.97, green: 0.48, blue: 0.22)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .photoCleaner:
            return LinearGradient(colors: [Color(red: 0.92, green: 0.32, blue: 0.68), brandViolet], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .spaceExplorer:
            return LinearGradient(colors: [brandTeal, brandEmerald], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .duplicates:
            return LinearGradient(colors: [Color(red: 0.66, green: 0.34, blue: 0.94), brandRose], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .startupItems:
            return LinearGradient(colors: [Color(red: 0.96, green: 0.46, blue: 0.16), brandAmber], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .exclusions:
            return LinearGradient(colors: [brandAmber, Color(red: 0.94, green: 0.45, blue: 0.16)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .settings:
            return LinearGradient(colors: [Color(red: 0.42, green: 0.48, blue: 0.62), brandIndigo], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    static func color(for category: AssociatedFileCategory) -> Color {
        switch category {
        case .appBundle: return brandIndigo
        case .applicationSupport: return Color(red: 0.36, green: 0.42, blue: 0.94)
        case .caches: return brandCyan
        case .preferences: return brandViolet
        case .containers, .groupContainers: return Color(red: 0.22, green: 0.54, blue: 0.96)
        case .savedState: return Color(red: 0.46, green: 0.50, blue: 0.62)
        case .logs: return brandEmerald
        case .launchAgents: return brandAmber
        case .httpStorages, .webKit: return Color(red: 0.14, green: 0.64, blue: 0.78)
        case .applicationScripts: return Color(red: 0.74, green: 0.38, blue: 0.88)
        case .systemManual: return brandAmber
        }
    }

    static func color(for category: JunkCategory) -> Color {
        switch category {
        case .userCaches: return brandCyan
        case .userLogs: return brandEmerald
        case .trash: return brandCoral
        case .developerJunk: return brandViolet
        }
    }

    static func color(for category: LargeFileCategory) -> Color {
        switch category {
        case .video: return brandRose
        case .archive: return brandAmber
        case .document: return brandIndigo
        case .image: return brandCyan
        case .audio: return brandViolet
        case .other: return brandEmerald
        }
    }

    static func color(for category: DevJunkCategory) -> Color {
        switch category {
        case .xcode: return brandBlue
        case .homebrew: return brandAmber
        case .nodeCaches: return brandEmerald
        case .devToolCaches: return brandIndigo
        case .aiAndDocker: return brandCyan
        case .rustTargets: return brandRose
        case .nodeModules: return brandViolet
        }
    }

    // MARK: - Animations

    static let snappySpring = Animation.spring(response: 0.28, dampingFraction: 0.82)
    static let bouncySpring = Animation.spring(response: 0.34, dampingFraction: 0.68)
    static let gentleEase = Animation.easeInOut(duration: 0.22)
}

// MARK: - Ambient Canvas Background

struct NeatCanvasBackground: View {
    let accent: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            (colorScheme == .dark
             ? Color(red: 0.085, green: 0.095, blue: 0.125)
             : Color(red: 0.955, green: 0.965, blue: 0.985))

            RadialGradient(
                colors: [
                    accent.opacity(colorScheme == .dark ? 0.14 : 0.08),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 520
            )

            RadialGradient(
                colors: [
                    NeatTheme.brandCyan.opacity(colorScheme == .dark ? 0.08 : 0.05),
                    Color.clear
                ],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.45), value: accent)
    }
}

// MARK: - Card Surface Modifier

struct NeatCardStyle: ViewModifier {
    var cornerRadius: CGFloat = 14
    var isHighlighted: Bool = false
    var accent: Color = NeatTheme.brandIndigo
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(colorScheme == .dark
                          ? Color(red: 0.13, green: 0.145, blue: 0.185).opacity(0.92)
                          : Color.white.opacity(0.92))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isHighlighted
                            ? accent.opacity(0.55)
                            : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)),
                        lineWidth: isHighlighted ? 1.5 : 1
                    )
            )
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.045),
                radius: isHighlighted ? 12 : 6,
                x: 0,
                y: isHighlighted ? 5 : 2
            )
    }
}

extension View {
    func neatCard(cornerRadius: CGFloat = 14, isHighlighted: Bool = false, accent: Color = NeatTheme.brandIndigo) -> some View {
        modifier(NeatCardStyle(cornerRadius: cornerRadius, isHighlighted: isHighlighted, accent: accent))
    }
}

// MARK: - Tactile Button Styles

struct NeatPrimaryButtonStyle: ButtonStyle {
    var gradient: LinearGradient = NeatTheme.brandGradient
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(gradient)
                    .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1.0) : 0.35)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(isEnabled ? 0.22 : 0.05), lineWidth: 1)
            )
            .shadow(
                color: isEnabled ? Color.black.opacity(configuration.isPressed ? 0.08 : 0.16) : .clear,
                radius: configuration.isPressed ? 3 : 8,
                x: 0,
                y: configuration.isPressed ? 1 : 4
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(NeatTheme.snappySpring, value: configuration.isPressed)
    }
}

struct NeatSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(isEnabled ? .primary : .tertiary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(colorScheme == .dark
                          ? Color.white.opacity(configuration.isPressed ? 0.14 : 0.08)
                          : Color.black.opacity(configuration.isPressed ? 0.09 : 0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(NeatTheme.snappySpring, value: configuration.isPressed)
    }
}
