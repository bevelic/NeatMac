import NeatMacCore
import SwiftUI

public enum AppThemePreset: String, CaseIterable, Identifiable, Sendable {
    case midnightDark
    case pureLight
    case auroraGlass
    case dawnIvory

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .midnightDark: return L10n.t("默认暗黑", "Midnight Dark")
        case .pureLight: return L10n.t("默认亮色", "Pure Light")
        case .auroraGlass: return L10n.t("极光玻璃", "Aurora Glass")
        case .dawnIvory: return L10n.t("晨曦暖玉", "Dawn Ivory")
        }
    }

    public var subtitle: String {
        switch self {
        case .midnightDark: return L10n.t("深邃午夜蓝黑，经典护眼高对比", "Deep midnight slate with crisp contrast")
        case .pureLight: return L10n.t("通透洁净浅色，贴合原生浅色体验", "Clean native light canvas and airy cards")
        case .auroraGlass: return L10n.t("深海靛紫极光光晕与冷调通透玻璃", "Deep indigo-teal aurora with cool translucent glass")
        case .dawnIvory: return L10n.t("温润米白象牙底色与柔光晨曦暖调", "Warm ivory canvas with soft amber sunlight glow")
        }
    }

    public var colorScheme: ColorScheme {
        switch self {
        case .midnightDark, .auroraGlass: return .dark
        case .pureLight, .dawnIvory: return .light
        }
    }

    public var isDark: Bool {
        colorScheme == .dark
    }

    public var isProExclusive: Bool {
        self == .auroraGlass || self == .dawnIvory
    }

    public var canvasBaseColor: Color {
        switch self {
        case .midnightDark: return Color(red: 0.085, green: 0.095, blue: 0.125)
        case .pureLight: return Color(red: 0.935, green: 0.948, blue: 0.972)
        case .auroraGlass: return Color(red: 0.055, green: 0.072, blue: 0.130)
        case .dawnIvory: return Color(red: 0.956, green: 0.934, blue: 0.898)
        }
    }

    public var primaryAmbientColor: Color? {
        switch self {
        case .midnightDark, .pureLight: return nil
        case .auroraGlass: return Color(red: 0.10, green: 0.78, blue: 0.76)
        case .dawnIvory: return Color(red: 0.94, green: 0.60, blue: 0.28)
        }
    }

    public var secondaryAmbientColor: Color {
        switch self {
        case .midnightDark: return NeatTheme.brandCyan
        case .pureLight: return NeatTheme.brandCyan
        case .auroraGlass: return Color(red: 0.56, green: 0.34, blue: 0.96)
        case .dawnIvory: return Color(red: 0.90, green: 0.42, blue: 0.44)
        }
    }

    public var cardFillColor: Color {
        switch self {
        case .midnightDark: return Color(red: 0.13, green: 0.145, blue: 0.185).opacity(0.92)
        case .pureLight: return Color.white.opacity(0.94)
        case .auroraGlass: return Color(red: 0.11, green: 0.14, blue: 0.22).opacity(0.76)
        case .dawnIvory: return Color(red: 0.996, green: 0.986, blue: 0.970).opacity(0.95)
        }
    }

    public var cardBorderColor: Color {
        switch self {
        case .midnightDark: return Color.white.opacity(0.08)
        case .pureLight: return Color.black.opacity(0.09)
        case .auroraGlass: return Color(red: 0.48, green: 0.85, blue: 0.96).opacity(0.18)
        case .dawnIvory: return Color(red: 0.58, green: 0.44, blue: 0.28).opacity(0.16)
        }
    }

    public var controlFillColor: Color {
        switch self {
        case .midnightDark: return Color.white.opacity(0.085)
        case .pureLight: return Color(red: 0.895, green: 0.912, blue: 0.945).opacity(0.92)
        case .auroraGlass: return Color(red: 0.16, green: 0.21, blue: 0.32).opacity(0.78)
        case .dawnIvory: return Color(red: 0.912, green: 0.878, blue: 0.830).opacity(0.92)
        }
    }

    public var controlHoverFillColor: Color {
        switch self {
        case .midnightDark: return Color.white.opacity(0.145)
        case .pureLight: return Color(red: 0.845, green: 0.872, blue: 0.920).opacity(0.96)
        case .auroraGlass: return Color(red: 0.21, green: 0.27, blue: 0.40).opacity(0.88)
        case .dawnIvory: return Color(red: 0.872, green: 0.832, blue: 0.776).opacity(0.96)
        }
    }

    public var controlBorderColor: Color {
        switch self {
        case .midnightDark: return Color.white.opacity(0.14)
        case .pureLight: return Color.black.opacity(0.15)
        case .auroraGlass: return Color(red: 0.52, green: 0.86, blue: 0.98).opacity(0.24)
        case .dawnIvory: return Color(red: 0.46, green: 0.34, blue: 0.20).opacity(0.22)
        }
    }

    public var inputFillColor: Color {
        switch self {
        case .midnightDark: return Color.white.opacity(0.065)
        case .pureLight: return Color.white.opacity(0.92)
        case .auroraGlass: return Color(red: 0.12, green: 0.16, blue: 0.26).opacity(0.78)
        case .dawnIvory: return Color(red: 0.995, green: 0.988, blue: 0.976).opacity(0.95)
        }
    }

    public var inputBorderColor: Color {
        switch self {
        case .midnightDark: return Color.white.opacity(0.11)
        case .pureLight: return Color.black.opacity(0.14)
        case .auroraGlass: return Color(red: 0.48, green: 0.85, blue: 0.96).opacity(0.20)
        case .dawnIvory: return Color(red: 0.48, green: 0.36, blue: 0.22).opacity(0.20)
        }
    }

    public var previewColors: [Color] {
        switch self {
        case .midnightDark: return [Color(red: 0.085, green: 0.095, blue: 0.125), NeatTheme.brandIndigo, NeatTheme.brandCyan]
        case .pureLight: return [Color(red: 0.955, green: 0.965, blue: 0.985), NeatTheme.brandBlue, NeatTheme.brandCyan]
        case .auroraGlass: return [Color(red: 0.055, green: 0.072, blue: 0.130), Color(red: 0.10, green: 0.78, blue: 0.76), Color(red: 0.56, green: 0.34, blue: 0.96)]
        case .dawnIvory: return [Color(red: 0.976, green: 0.958, blue: 0.928), Color(red: 0.95, green: 0.62, blue: 0.30), Color(red: 0.92, green: 0.44, blue: 0.46)]
        }
    }
}

public enum AppAccentChoice: String, CaseIterable, Identifiable, Sendable {
    case dynamic
    case indigo
    case cyan
    case emerald
    case amber
    case rose

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dynamic: return L10n.t("按模块自适应", "Dynamic")
        case .indigo: return L10n.t("经典靛蓝", "Indigo")
        case .cyan: return L10n.t("极光青", "Cyan")
        case .emerald: return L10n.t("翡翠绿", "Emerald")
        case .amber: return L10n.t("琥珀金", "Amber")
        case .rose: return L10n.t("珊瑚粉", "Rose")
        }
    }

    public var color: Color? {
        switch self {
        case .dynamic: return nil
        case .indigo: return NeatTheme.brandIndigo
        case .cyan: return NeatTheme.brandCyan
        case .emerald: return NeatTheme.brandEmerald
        case .amber: return NeatTheme.brandAmber
        case .rose: return NeatTheme.brandRose
        }
    }

    public var swatchColor: Color {
        color ?? NeatTheme.brandIndigo
    }
}

public enum ToastStylePreset: String, CaseIterable, Identifiable, Sendable {
    case liquidGlass
    case tintedPill
    case elevatedCard
    case minimal

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .liquidGlass: return L10n.t("液态柔光", "Liquid Glow")
        case .tintedPill: return L10n.t("语义微彩", "Tinted Pill")
        case .elevatedCard: return L10n.t("高对比悬浮", "Elevated Card")
        case .minimal: return L10n.t("极简轻盈", "Minimal")
        }
    }

    public var subtitle: String {
        switch self {
        case .liquidGlass: return L10n.t("通透液态玻璃配柔和光晕，兼顾灵动与醒目", "Translucent liquid glass with balanced luminous presence")
        case .tintedPill: return L10n.t("轻盈语义微彩胶囊，清晰区分提示类型", "Soft semantic color tint for instant visual clarity")
        case .elevatedCard: return L10n.t("原生浮层质感配左侧色条，稳重高对比", "Crisp macOS-style floating banner with accent bar")
        case .minimal: return L10n.t("低调纯净半透明胶囊，最小化视觉打扰", "Subtle, clean frosted pill with minimal distraction")
        }
    }
}

public struct NeatAppearance: Equatable, Sendable {
    public var theme: AppThemePreset = .midnightDark
    public var accentChoice: AppAccentChoice = .dynamic
    public var enableLiquidGlass: Bool = true
    public var toastStyle: ToastStylePreset = .liquidGlass
    public var toastDuration: Double = 3.0

    public init(
        theme: AppThemePreset = .midnightDark,
        accentChoice: AppAccentChoice = .dynamic,
        enableLiquidGlass: Bool = true,
        toastStyle: ToastStylePreset = .liquidGlass,
        toastDuration: Double = 3.0
    ) {
        self.theme = theme
        self.accentChoice = accentChoice
        self.enableLiquidGlass = enableLiquidGlass
        self.toastStyle = toastStyle
        self.toastDuration = toastDuration
    }

    public func resolvedAccent(for section: SidebarSection) -> Color {
        accentChoice.color ?? NeatTheme.accent(for: section)
    }
}

private struct NeatAppearanceKey: EnvironmentKey {
    static let defaultValue = NeatAppearance()
}

extension EnvironmentValues {
    public var neatAppearance: NeatAppearance {
        get { self[NeatAppearanceKey.self] }
        set { self[NeatAppearanceKey.self] = newValue }
    }
}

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
        case .packageUpdates: return brandCyan
        case .leftovers: return brandViolet
        case .systemJunk: return brandEmerald
        case .developerCleaner: return Color(red: 0.38, green: 0.34, blue: 0.94)
        case .largeFiles: return brandRose
        case .photoCleaner: return Color(red: 0.92, green: 0.32, blue: 0.68)
        case .spaceExplorer: return brandTeal
        case .duplicates: return Color(red: 0.66, green: 0.34, blue: 0.94)
        case .startupItems: return Color(red: 0.96, green: 0.46, blue: 0.16)
        case .purePaste: return Color(red: 0.06, green: 0.68, blue: 0.66)
        case .keepAwake: return Color(red: 0.92, green: 0.56, blue: 0.14)
        case .settings: return Color(red: 0.42, green: 0.48, blue: 0.62)
        }
    }

    static func gradient(for section: SidebarSection) -> LinearGradient {
        switch section {
        case .overview:
            return LinearGradient(colors: [brandBlue, brandCyan], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .uninstaller:
            return LinearGradient(colors: [brandIndigo, Color(red: 0.22, green: 0.52, blue: 0.98)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .packageUpdates:
            return LinearGradient(colors: [brandBlue, brandIndigo], startPoint: .topLeading, endPoint: .bottomTrailing)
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
        case .purePaste:
            return LinearGradient(colors: [Color(red: 0.06, green: 0.68, blue: 0.66), brandBlue], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .keepAwake:
            return LinearGradient(colors: [Color(red: 0.95, green: 0.60, blue: 0.16), Color(red: 0.88, green: 0.36, blue: 0.22)], startPoint: .topLeading, endPoint: .bottomTrailing)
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
    @Environment(\.neatAppearance) private var appearance

    var body: some View {
        let primaryGlow = appearance.theme.primaryAmbientColor ?? (appearance.accentChoice.color ?? accent)
        let secondaryGlow = appearance.theme.secondaryAmbientColor
        let isSpecial = appearance.theme == .auroraGlass || appearance.theme == .dawnIvory

        ZStack {
            appearance.theme.canvasBaseColor

            RadialGradient(
                colors: [
                    primaryGlow.opacity(isSpecial ? (colorScheme == .dark ? 0.22 : 0.16) : (colorScheme == .dark ? 0.14 : 0.08)),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 560
            )

            RadialGradient(
                colors: [
                    secondaryGlow.opacity(isSpecial ? (colorScheme == .dark ? 0.16 : 0.11) : (colorScheme == .dark ? 0.08 : 0.05)),
                    Color.clear
                ],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: 460
            )
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.45), value: primaryGlow)
        .animation(.easeInOut(duration: 0.45), value: appearance.theme)
    }
}

// MARK: - Card Surface Modifier

struct NeatCardStyle: ViewModifier {
    var cornerRadius: CGFloat = 14
    var isHighlighted: Bool = false
    var accent: Color = NeatTheme.brandIndigo
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    func body(content: Content) -> some View {
        let effectiveAccent = appearance.accentChoice.color ?? accent
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .background {
                if appearance.enableLiquidGlass && appearance.theme == .auroraGlass {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay(shape.fill(appearance.theme.cardFillColor))
                } else {
                    shape.fill(appearance.theme.cardFillColor)
                }
            }
            .overlay(
                shape.strokeBorder(
                    isHighlighted
                        ? AnyShapeStyle(effectiveAccent.opacity(0.55))
                        : (appearance.enableLiquidGlass
                           ? AnyShapeStyle(LinearGradient(
                               colors: [
                                   Color.white.opacity(colorScheme == .dark ? 0.16 : 0.65),
                                   appearance.theme.cardBorderColor
                               ],
                               startPoint: .top,
                               endPoint: .bottom
                           ))
                           : AnyShapeStyle(appearance.theme.cardBorderColor)),
                    lineWidth: isHighlighted ? 1.5 : 1
                )
            )
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.05),
                radius: isHighlighted ? 12 : 6,
                x: 0,
                y: isHighlighted ? 5 : 2
            )
    }
}

/// Restrained macOS 26+ Liquid Glass surface modifier for floating controls & bars,
/// falling back cleanly to translucent material + specular edge on macOS 14–15 or when disabled.
struct NeatLiquidGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color = .clear
    var interactive: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if appearance.enableLiquidGlass, #available(macOS 26.0, *) {
            if interactive {
                content.glassEffect(.regular.tint(tint).interactive(), in: shape)
            } else {
                content.glassEffect(.regular.tint(tint), in: shape)
            }
        } else {
            fallbackSurface(content)
        }
        #else
        fallbackSurface(content)
        #endif
    }

    private func fallbackSurface(_ content: Content) -> some View {
        content
            .background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay(shape.fill(tint))
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.68),
                            Color.white.opacity(colorScheme == .dark ? 0.06 : 0.18)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.85
                )
            )
    }
}

extension View {
    func neatCard(cornerRadius: CGFloat = 14, isHighlighted: Bool = false, accent: Color = NeatTheme.brandIndigo) -> some View {
        modifier(NeatCardStyle(cornerRadius: cornerRadius, isHighlighted: isHighlighted, accent: accent))
    }

    func neatLiquidGlass<S: InsettableShape>(
        in shape: S,
        tint: Color = .clear,
        interactive: Bool = false
    ) -> some View {
        modifier(NeatLiquidGlassModifier(shape: shape, tint: tint, interactive: interactive))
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
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(gradient)
                    .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1.0) : 0.35)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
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
    var compact: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let h: CGFloat = compact ? 28 : 32
        let r: CGFloat = compact ? 8 : 9
        let theme = appearance.theme
        configuration.label
            .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
            .foregroundStyle(isEnabled ? .primary : .tertiary)
            .padding(.horizontal, compact ? 10 : 12)
            .frame(height: h)
            .background(
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .fill(configuration.isPressed ? theme.controlHoverFillColor : theme.controlFillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(theme.controlBorderColor, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.06), radius: 2.5, y: 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(NeatTheme.snappySpring, value: configuration.isPressed)
    }
}
