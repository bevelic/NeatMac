import AppKit
import NeatMacCore
import SwiftUI

struct FileIconView: View {
    let url: URL
    var size: CGFloat = 24

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
    }
}

struct DeletionModeBar: View {
    @Binding var mode: DeletionMode
    var compact: Bool = false
    @Namespace private var pillNS
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(DeletionMode.allCases) { item in
                    let isSelected = mode == item
                    let pillColor = item == .permanentDelete ? NeatTheme.brandCoral : NeatTheme.brandIndigo
                    Button {
                        withAnimation(NeatTheme.snappySpring) {
                            mode = item
                        }
                    } label: {
                        HStack(spacing: 4.5) {
                            Image(systemName: item == .moveToTrash ? "trash" : "flame.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text(item.shortTitle)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .foregroundStyle(isSelected ? .white : .secondary)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(pillColor)
                                    .matchedGeometryEffect(id: "deletionModePill", in: pillNS)
                                    .shadow(color: pillColor.opacity(0.32), radius: 4, y: 2)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.055))
            )
            .fixedSize(horizontal: true, vertical: false)

            if mode == .permanentDelete {
                Label(compact ? "需二次确认" : "不可恢复 · 需二次确认", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(NeatTheme.brandCoral)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .transition(.opacity.combined(with: .move(edge: .leading)))
            }
        }
        .animation(NeatTheme.snappySpring, value: mode)
    }
}

struct RunningAppBanner: View {
    let app: InstalledApp
    let isQuitting: Bool
    let onQuit: (Bool) -> Void

    @State private var pulse = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(NeatTheme.brandAmber.opacity(0.28))
                    .frame(width: 28, height: 28)
                    .scaleEffect(pulse ? 1.25 : 0.9)
                    .opacity(pulse ? 0.2 : 0.8)
                    .animation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true), value: pulse)
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(NeatTheme.brandAmber)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("「\(app.name)」当前正在运行")
                    .font(.subheadline.weight(.semibold))
                Text("卸载前建议先退出应用，避免文件被占用或数据异常。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if isQuitting {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button("一键退出") {
                    onQuit(false)
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.warningGradient))

                Button("强制退出") {
                    onQuit(true)
                }
                .buttonStyle(NeatSecondaryButtonStyle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(NeatTheme.brandAmber.opacity(0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(NeatTheme.brandAmber.opacity(0.32), lineWidth: 1)
        )
        .onAppear { pulse = true }
    }
}

struct ScannedFileRow: View {
    let item: ScannedFileItem
    let isSelected: Bool
    var allowToggleManual: Bool = false
    let onToggle: () -> Void
    let onExclude: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 11) {
            if item.requiresManualAction && !allowToggleManual {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(NeatTheme.brandAmber)
                    .frame(width: 18)
                    .help(item.manualReason ?? "受系统保护")
            } else {
                NeatCheckbox(
                    isChecked: isSelected,
                    accent: item.requiresManualAction ? NeatTheme.brandAmber : NeatTheme.color(for: item.category),
                    action: onToggle
                )
            }

            FileIconView(url: item.url, size: 24)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(item.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)

                    NeatBadgePill(
                        text: item.category.rawValue,
                        color: NeatTheme.color(for: item.category),
                        icon: item.requiresManualAction ? "hand.raised.fill" : nil
                    )
                }

                Text(item.url.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let reason = item.manualReason {
                    Text(reason)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(NeatTheme.brandAmber)
                }
            }

            Spacer(minLength: 10)

            Text(ByteFormat.string(from: item.size))
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)

            HStack(spacing: 2) {
                if !item.requiresManualAction {
                    NeatIconActionButton(
                        systemImage: "shield.slash",
                        helpText: "加入排除列表",
                        tint: NeatTheme.brandAmber,
                        action: onExclude
                    )
                }

                NeatIconActionButton(
                    systemImage: "magnifyingglass",
                    helpText: "在访达中显示",
                    tint: NeatTheme.brandIndigo,
                    action: { RunningAppController.revealInFinder(item.url) }
                )
            }
            .opacity(isHovered ? 1.0 : 0.55)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHovered
                      ? (colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.035))
                      : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if !item.requiresManualAction || allowToggleManual {
                onToggle()
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}

struct ToastCloseButton: View {
    var helpText: String = "关闭"
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        isHovered
                            ? (colorScheme == .dark ? Color.white.opacity(0.24) : Color.black.opacity(0.14))
                            : (colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.07))
                    )
                Circle()
                    .strokeBorder(
                        colorScheme == .dark
                            ? Color.white.opacity(isHovered ? 0.34 : 0.16)
                            : Color.black.opacity(isHovered ? 0.18 : 0.08),
                        lineWidth: 0.75
                    )
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(isHovered ? .primary : .secondary)
            }
            .frame(width: 22, height: 22)
            .contentShape(Circle())
            .scaleEffect(isHovered ? 1.06 : 1.0)
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}

struct LiquidGlassToastModifier: ViewModifier {
    var tint: Color = NeatTheme.brandCyan
    var maxWidth: CGFloat = 540
    var cornerRadius: CGFloat = 22
    var isCapsule: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    func body(content: Content) -> some View {
        let style = appearance.toastStyle
        let effectiveCapsule = isCapsule && style != .elevatedCard

        Group {
            if effectiveCapsule {
                styledContainer(content, shape: Capsule(), style: style)
            } else {
                styledContainer(content, shape: RoundedRectangle(cornerRadius: style == .elevatedCard ? 14 : cornerRadius, style: .continuous), style: style)
            }
        }
        .frame(maxWidth: maxWidth)
    }

    @ViewBuilder
    private func styledContainer<S: InsettableShape>(_ content: Content, shape: S, style: ToastStylePreset) -> some View {
        switch style {
        case .liquidGlass:
            liquidGlowSurface(content, shape: shape)
        case .tintedPill:
            tintedPillSurface(content, shape: shape)
        case .elevatedCard:
            elevatedCardSurface(content, shape: shape)
        case .minimal:
            minimalSurface(content, shape: shape)
        }
    }

    @ViewBuilder
    private func liquidGlowSurface<S: InsettableShape>(_ content: Content, shape: S) -> some View {
        let luminousOverlay = LinearGradient(
            colors: [
                Color.white.opacity(colorScheme == .dark ? 0.14 : 0.65),
                tint.opacity(colorScheme == .dark ? 0.16 : 0.10)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        #if compiler(>=6.2)
        if appearance.enableLiquidGlass, #available(macOS 26.0, *) {
            content
                .background(shape.fill(luminousOverlay))
                .glassEffect(.regular.tint(tint.opacity(colorScheme == .dark ? 0.24 : 0.14)).interactive(), in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.42 : 0.85),
                                tint.opacity(colorScheme == .dark ? 0.48 : 0.34)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                )
                .shadow(color: tint.opacity(colorScheme == .dark ? 0.24 : 0.14), radius: 14, y: 6)
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.12), radius: 18, y: 8)
        } else {
            fallbackGlass(content, shape: shape, tintStrength: colorScheme == .dark ? 0.18 : 0.11, borderBoost: true)
        }
        #else
        fallbackGlass(content, shape: shape, tintStrength: colorScheme == .dark ? 0.18 : 0.11, borderBoost: true)
        #endif
    }

    @ViewBuilder
    private func tintedPillSurface<S: InsettableShape>(_ content: Content, shape: S) -> some View {
        let fill = shape
            .fill(.regularMaterial)
            .overlay(shape.fill(tint.opacity(colorScheme == .dark ? 0.24 : 0.15)))
        content
            .background(fill)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            tint.opacity(colorScheme == .dark ? 0.62 : 0.48),
                            Color.white.opacity(colorScheme == .dark ? 0.22 : 0.60)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.1
                )
            )
            .shadow(color: tint.opacity(colorScheme == .dark ? 0.28 : 0.16), radius: 14, y: 6)
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.10), radius: 14, y: 6)
    }

    @ViewBuilder
    private func elevatedCardSurface<S: InsettableShape>(_ content: Content, shape: S) -> some View {
        content
            .padding(.leading, 8)
            .background {
                shape
                    .fill(colorScheme == .dark
                          ? Color(red: 0.16, green: 0.18, blue: 0.23).opacity(0.96)
                          : Color.white.opacity(0.97))
            }
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(tint)
                    .frame(width: 3.5)
                    .padding(.vertical, 8)
                    .padding(.leading, 6)
            }
            .overlay(
                shape.strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.09),
                    lineWidth: 1
                )
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.48 : 0.16), radius: 20, y: 10)
    }

    @ViewBuilder
    private func minimalSurface<S: InsettableShape>(_ content: Content, shape: S) -> some View {
        #if compiler(>=6.2)
        if appearance.enableLiquidGlass, #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.26 : 0.08), radius: 12, y: 5)
        } else {
            fallbackGlass(content, shape: shape, tintStrength: 0.03, borderBoost: false)
        }
        #else
        fallbackGlass(content, shape: shape, tintStrength: 0.03, borderBoost: false)
        #endif
    }

    private func fallbackGlass<S: InsettableShape>(
        _ content: Content,
        shape: S,
        tintStrength: Double,
        borderBoost: Bool
    ) -> some View {
        content
            .background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay(
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? (borderBoost ? 0.18 : 0.10) : 0.52),
                                    tint.opacity(tintStrength),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    )
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? (borderBoost ? 0.38 : 0.22) : 0.78),
                            tint.opacity(borderBoost ? (colorScheme == .dark ? 0.44 : 0.32) : 0.14),
                            Color.white.opacity(colorScheme == .dark ? 0.10 : 0.25)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.14), radius: 18, y: 8)
    }
}

extension View {
    func liquidGlassToast(
        tint: Color = NeatTheme.brandCyan,
        maxWidth: CGFloat = 540,
        cornerRadius: CGFloat = 20,
        isCapsule: Bool = false
    ) -> some View {
        modifier(LiquidGlassToastModifier(tint: tint, maxWidth: maxWidth, cornerRadius: cornerRadius, isCapsule: isCapsule))
    }
}

struct DeletionSummaryBanner: View {
    let summary: DeletionSummary
    var onRetryWithAdmin: (() -> Void)? = nil
    let onDismiss: () -> Void

    @State private var isHovered = false
    @Environment(\.neatAppearance) private var appearance

    private var summaryTaskKey: String {
        "\(summary.succeededURLs.count)-\(summary.freedBytes)-\(summary.failures.count)-\(summary.skippedManualURLs.count)-\(summary.usedAdminPrivileges)-\(appearance.toastDuration)"
    }

    var body: some View {
        let isCleanSuccess = summary.failures.isEmpty
        let tint = isCleanSuccess ? NeatTheme.brandEmerald : NeatTheme.brandAmber
        let isSingleLine = summary.failures.isEmpty && summary.skippedManualURLs.isEmpty

        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.22))
                    .frame(width: 28, height: 28)
                Image(systemName: isCleanSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    let actionText = summary.mode == .moveToTrash ? "已移到废纸篓" : "已永久删除"
                    Text("\(actionText) \(summary.succeededURLs.count) 项，成功释放 \(ByteFormat.string(from: summary.freedBytes))")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if summary.usedAdminPrivileges {
                        NeatBadgePill(text: "已使用管理员权限", color: NeatTheme.brandIndigo, icon: "key.fill")
                    }
                }

                if !summary.failures.isEmpty {
                    Text("有 \(summary.failures.count) 项未能删除：\(summary.failures.first?.reason ?? "")")
                        .font(.caption)
                        .foregroundStyle(NeatTheme.brandAmber)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !summary.skippedManualURLs.isEmpty {
                    Text("已跳过 \(summary.skippedManualURLs.count) 个需手动处理的系统级文件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !summary.permissionBlockedURLs.isEmpty {
                if let onRetryWithAdmin {
                    Button("管理员权限重试") {
                        onRetryWithAdmin()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)
                }
                if summary.usedAdminPrivileges {
                    Button("完全磁盘访问") {
                        RunningAppController.openFullDiskAccessSettings()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)
                }
            }

            ToastCloseButton(helpText: "关闭提示", action: onDismiss)
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .padding(.vertical, 8.5)
        .liquidGlassToast(tint: tint, maxWidth: 620, cornerRadius: 18, isCapsule: isSingleLine)
        .onHover { hovering in
            isHovered = hovering
        }
        .task(id: summaryTaskKey) {
            // Keep warning summaries with retry buttons visible slightly longer
            let duration = summary.permissionBlockedURLs.isEmpty
                ? appearance.toastDuration
                : max(appearance.toastDuration, 6.0)
            var elapsed: Double = 0
            while elapsed < duration {
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { return }
                if !isHovered {
                    elapsed += 0.2
                }
            }
            onDismiss()
        }
    }
}

struct FloatingBottomDock<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    var body: some View {
        HStack(spacing: 14) {
            content
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background {
            if appearance.enableLiquidGlass {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.06 : 0.35),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            } else {
                Rectangle().fill(.ultraThinMaterial)
            }
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.07))
                .frame(height: 1)
        }
    }
}

/// Modern native macOS dropdown button with pixel-accurate height (32pt standard / 28pt compact),
/// visible button surface, hover feedback, and consistent chevron indicator.
/// Visual chrome is rendered purely in SwiftUI beneath a transparent native Menu hit target,
/// avoiding AppKit NSPopUpButton stripping custom padding, tint colors, and trailing chevrons.
struct NeatDropdownButton<MenuContent: View>: View {
    let title: String
    var icon: String? = nil
    var iconTint: Color = .secondary
    var compact: Bool = false
    var maxTitleWidth: CGFloat? = nil
    var expandToFill: Bool = false
    var showProBadge: Bool = false
    var helpText: String? = nil
    @ViewBuilder let menuContent: () -> MenuContent

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let height: CGFloat = compact ? 28 : 32
        let radius: CGFloat = compact ? 8 : 9
        let theme = appearance.theme

        HStack(spacing: compact ? 5.5 : 6.5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
                    .foregroundStyle(isEnabled ? iconTint : Color.secondary.opacity(0.45))
            }
            if let maxTitleWidth, !expandToFill {
                MaxWidthFittingLayout(maxWidth: maxTitleWidth) {
                    Text(title)
                        .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                        .foregroundStyle(isEnabled ? .primary : .tertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            } else {
                Text(title)
                    .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                    .foregroundStyle(isEnabled ? .primary : .tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if showProBadge {
                NeatProBadge()
            }
            if expandToFill {
                Spacer(minLength: 4)
            }
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: compact ? 9 : 10, weight: .semibold))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .padding(.leading, 1)
        }
        .padding(.horizontal, compact ? 10 : 12)
        .frame(height: height)
        .frame(maxWidth: expandToFill ? .infinity : nil, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(isHovered ? theme.controlHoverFillColor : theme.controlFillColor)
        }
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(theme.controlBorderColor.opacity(isHovered ? 1.35 : 1.0), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.06), radius: 2.5, y: 1)
        .overlay {
            Menu {
                menuContent()
            } label: {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        }
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
        .help(helpText ?? "")
    }
}

/// Caps a subview's width at `maxWidth` while hugging smaller intrinsic widths without greedy expansion.
private struct MaxWidthFittingLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let clampedWidth = min(proposal.width ?? maxWidth, maxWidth)
        return subview.sizeThatFits(ProposedViewSize(width: clampedWidth, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Native macOS Liquid Glass segmented control with smooth matchedGeometryEffect pill,
/// unified 32pt (standard) / 28pt (compact) height, replacing legacy rectangular segmented Pickers.
struct NeatSegmentedOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var icon: String? = nil

    var id: Value { value }
}

struct NeatSegmentedControl<Value: Hashable>: View {
    let options: [NeatSegmentedOption<Value>]
    @Binding var selection: Value
    var compact: Bool = false
    var expandEqualWidth: Bool = false

    @Namespace private var pillNS
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let totalHeight: CGFloat = compact ? 28 : 32
        let inset: CGFloat = 3
        let pillHeight: CGFloat = totalHeight - inset * 2

        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = selection == option.value
                Button {
                    withAnimation(NeatTheme.snappySpring) {
                        selection = option.value
                    }
                } label: {
                    HStack(spacing: 4.5) {
                        if let icon = option.icon {
                            Image(systemName: icon)
                                .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                        }
                        Text(option.title)
                            .font(compact ? .caption.weight(isSelected ? .semibold : .medium) : .subheadline.weight(isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, compact ? 10 : 12)
                    .frame(height: pillHeight)
                    .frame(maxWidth: expandEqualWidth ? .infinity : nil)
                    .foregroundStyle(isSelected ? (isEnabled ? .primary : .secondary) : .secondary)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.16) : Color.white.opacity(0.96))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.85),
                                            lineWidth: 0.75
                                        )
                                )
                                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.08), radius: 4, y: 1)
                                .matchedGeometryEffect(id: "neatSegPill", in: pillNS)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(inset)
        .frame(height: totalHeight)
        .neatLiquidGlass(in: Capsule(), tint: Color.primary.opacity(0.03), interactive: true)
        .opacity(isEnabled ? 1.0 : 0.55)
    }
}

/// Reusable quick-select dropdown for common macOS folders + external volumes + custom NSOpenPanel picker.
struct QuickFolderMenuButton: View {
    struct FolderPreset: Identifiable, Hashable {
        let id: String
        let title: String
        let systemImage: String
        let url: URL
    }

    let currentURL: URL
    let accent: Color
    var compact: Bool = false
    var panelTitle: String = "选择扫描目录"
    let onSelect: (URL) -> Void

    private static func commonPresets() -> [FolderPreset] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL

        let candidates: [(String, String, URL)] = [
            (L10n.t("个人目录 (~)", "Home (~)"), "house.fill", home),
            (L10n.t("下载", "Downloads"), "arrow.down.circle.fill", home.appendingPathComponent("Downloads", isDirectory: true)),
            (L10n.t("桌面", "Desktop"), "menubar.dock.rectangle", home.appendingPathComponent("Desktop", isDirectory: true)),
            (L10n.t("文稿", "Documents"), "doc.text.fill", home.appendingPathComponent("Documents", isDirectory: true)),
            (L10n.t("图片", "Pictures"), "photo.fill", home.appendingPathComponent("Pictures", isDirectory: true)),
            (L10n.t("影片", "Movies"), "film.fill", home.appendingPathComponent("Movies", isDirectory: true)),
            (L10n.t("音乐", "Music"), "music.note.list", home.appendingPathComponent("Music", isDirectory: true)),
            (
                L10n.t("iCloud 云盘", "iCloud Drive"),
                "icloud.fill",
                home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
            )
        ]

        var result: [FolderPreset] = []
        for (title, icon, url) in candidates {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                result.append(FolderPreset(id: url.standardizedFileURL.path, title: title, systemImage: icon, url: url.standardizedFileURL))
            }
        }
        return result
    }

    private static func externalVolumes() -> [FolderPreset] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: URL(fileURLWithPath: "/Volumes", isDirectory: true),
            includingPropertiesForKeys: [.volumeIsInternalKey, .volumeIsRootFileSystemKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var volumes: [FolderPreset] = []
        for url in urls {
            let values = try? url.resourceValues(forKeys: [.volumeIsRootFileSystemKey])
            if values?.volumeIsRootFileSystem == true { continue }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                volumes.append(FolderPreset(
                    id: url.standardizedFileURL.path,
                    title: url.lastPathComponent,
                    systemImage: "externaldrive.fill",
                    url: url.standardizedFileURL
                ))
            }
        }
        return volumes.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var currentDisplayName: String {
        let stdPath = currentURL.standardizedFileURL.path
        if let preset = Self.commonPresets().first(where: { $0.id == stdPath }) {
            return preset.title
        }
        if stdPath == "/" {
            return "Macintosh HD"
        }
        return currentURL.lastPathComponent
    }

    var body: some View {
        let presets = Self.commonPresets()
        let volumes = Self.externalVolumes()
        let currentPath = currentURL.standardizedFileURL.path

        NeatDropdownButton(
            title: currentDisplayName,
            icon: "folder.fill",
            iconTint: accent,
            compact: compact,
            helpText: currentURL.path
        ) {
            Section(L10n.t("常用目录", "Common Folders")) {
                ForEach(presets) { preset in
                    let isCurrent = preset.id == currentPath
                    Button {
                        onSelect(preset.url)
                    } label: {
                        Label(isCurrent ? "\(preset.title) · 当前" : preset.title, systemImage: preset.systemImage)
                    }
                }
            }

            if !volumes.isEmpty {
                Section(L10n.t("外接磁盘", "External Drives")) {
                    ForEach(volumes) { vol in
                        let isCurrent = vol.id == currentPath
                        Button {
                            onSelect(vol.url)
                        } label: {
                            Label(isCurrent ? "\(vol.title) · 当前" : vol.title, systemImage: vol.systemImage)
                        }
                    }
                }
            }

            Divider()

            Button {
                chooseCustomDirectory()
            } label: {
                Label(L10n.t("选择任意目录…", "Choose Custom Folder…"), systemImage: "folder.badge.plus")
            }
        }
    }

    private func chooseCustomDirectory() {
        let panel = NSOpenPanel()
        panel.title = panelTitle
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = currentURL
        if panel.runModal() == .OK, let url = panel.url {
            onSelect(url.standardizedFileURL)
        }
    }
}

struct DeletionProgressOverlay: View {
    let progress: DeletionProgress
    @State private var pulse = false
    @Environment(\.colorScheme) private var colorScheme

    private var accentColor: Color {
        if progress.phase == .awaitingAdmin {
            return NeatTheme.brandAmber
        }
        return progress.mode == .permanentDelete ? NeatTheme.brandCoral : NeatTheme.brandIndigo
    }

    private var barGradient: LinearGradient {
        if progress.phase == .awaitingAdmin {
            return NeatTheme.warningGradient
        }
        return progress.mode == .permanentDelete ? NeatTheme.destructiveGradient : NeatTheme.brandGradient
    }

    private var percentage: Int {
        Int((progress.fractionCompleted * 100).rounded())
    }

    var body: some View {
        ZStack {
            Color.black.opacity(colorScheme == .dark ? 0.45 : 0.24)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                // Animated emblem
                ZStack {
                    Circle()
                        .fill(accentColor.opacity(0.18))
                        .frame(width: 72, height: 72)
                        .scaleEffect(pulse ? 1.18 : 0.92)
                        .opacity(pulse ? 0.25 : 0.85)
                        .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true), value: pulse)

                    Circle()
                        .fill(barGradient)
                        .frame(width: 52, height: 52)
                        .shadow(color: accentColor.opacity(0.4), radius: 10, y: 4)

                    Image(systemName: progress.phase == .awaitingAdmin ? "key.fill" : (progress.mode == .permanentDelete ? "flame.fill" : "trash.fill"))
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(spacing: 5) {
                    Text(progress.phase == .awaitingAdmin
                         ? "等待管理员授权…"
                         : (progress.mode == .permanentDelete ? "正在永久删除文件…" : "正在移到废纸篓…"))
                        .font(.title3.bold())

                    HStack(spacing: 6) {
                        Text("已处理 \(progress.completedCount) / \(progress.totalCount) 项")
                        if progress.totalBytes > 0 {
                            Text("·").foregroundStyle(.quaternary)
                            Text("已释放 \(ByteFormat.string(from: progress.freedBytes)) / \(ByteFormat.string(from: progress.totalBytes))")
                                .foregroundStyle(accentColor)
                                .fontWeight(.semibold)
                        }
                    }
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .animation(NeatTheme.snappySpring, value: progress.completedCount)
                }

                // Gradient progress bar
                VStack(spacing: 7) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.08))

                            Capsule()
                                .fill(barGradient)
                                .frame(width: max(12, geo.size.width * CGFloat(progress.fractionCompleted)))
                                .shadow(color: accentColor.opacity(0.45), radius: 5, y: 1)
                                .animation(.easeOut(duration: 0.2), value: progress.fractionCompleted)
                        }
                    }
                    .frame(height: 9)

                    HStack {
                        Text(progress.currentItemName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer(minLength: 12)

                        Text("\(percentage)%")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(accentColor)
                            .contentTransition(.numericText())
                    }
                }
            }
            .padding(28)
            .frame(width: 440)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(accentColor.opacity(0.28), lineWidth: 1.2)
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.5 : 0.2), radius: 28, y: 12)
        }
        .onAppear { pulse = true }
    }
}

struct UpdateAvailableSheetView: View {
    let currentVersion: String
    let info: AppUpdateInfo
    let phase: UpdateInstallPhase
    let onStartDownload: () -> Void
    let onCancelDownload: () -> Void
    let onInstallAndRelaunch: () -> Void
    let onOpenReleasePage: () -> Void
    let onSkip: () -> Void
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(NeatTheme.brandGradient)
                        .frame(width: 48, height: 48)
                        .shadow(color: NeatTheme.brandIndigo.opacity(0.35), radius: 8, y: 4)
                    Image(systemName: headerIcon)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("发现新版本 \(info.title)")
                        .font(.title3.bold())
                    HStack(spacing: 6) {
                        NeatBadgePill(text: "v\(currentVersion)", color: .secondary)
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                        NeatBadgePill(text: "v\(info.version)", color: NeatTheme.brandIndigo, icon: "sparkles")
                    }
                }

                Spacer()

                NeatIconActionButton(systemImage: "xmark", helpText: "关闭", tint: .primary, action: onClose)
            }

            Divider().opacity(0.5)

            VStack(alignment: .leading, spacing: 6) {
                Text("更新说明")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ScrollView {
                    Text(info.releaseNotes.isEmpty ? "包含性能优化与问题修复，建议更新体验最新版本。" : info.releaseNotes)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(12)
                }
                .frame(height: 132)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.035))
                )
            }

            // Dynamic download / extract / ready status section
            phaseStatusView

            // Bottom action buttons
            HStack(spacing: 10) {
                switch phase {
                case .idle:
                    Button("忽略此版本") {
                        onSkip()
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                    Spacer()

                    Button("查看 Release") {
                        onOpenReleasePage()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())

                    Button {
                        onStartDownload()
                    } label: {
                        Label("下载新版", systemImage: "arrow.down.to.line")
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.brandGradient))

                case .downloading:
                    Spacer()
                    Button("取消下载") {
                        onCancelDownload()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())

                case .extracting, .installing:
                    Spacer()

                case .readyToInstall:
                    Button("稍后安装") {
                        onClose()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())

                    Spacer()

                    Button {
                        onInstallAndRelaunch()
                    } label: {
                        Label("安装并重启", systemImage: "arrow.clockwise.circle.fill")
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(
                        gradient: LinearGradient(
                            colors: [NeatTheme.brandEmerald, NeatTheme.brandCyan],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    ))

                case .failed:
                    Button("查看 Release") {
                        onOpenReleasePage()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())

                    Spacer()

                    Button {
                        onStartDownload()
                    } label: {
                        Label("重试下载", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.brandGradient))
                }
            }
        }
        .padding(22)
        .frame(width: 470)
    }

    private var headerIcon: String {
        switch phase {
        case .readyToInstall: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        default: return "arrow.down.circle.fill"
        }
    }

    @ViewBuilder
    private var phaseStatusView: some View {
        switch phase {
        case .idle:
            EmptyView()

        case .downloading(let received, let total, let fraction):
            VStack(spacing: 7) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))
                        Capsule()
                            .fill(NeatTheme.brandGradient)
                            .frame(width: max(10, geo.size.width * CGFloat(fraction)))
                            .shadow(color: NeatTheme.brandCyan.opacity(0.45), radius: 4, y: 1)
                            .animation(.easeOut(duration: 0.16), value: fraction)
                    }
                }
                .frame(height: 8)

                HStack {
                    Text(total > 0
                         ? "正在下载… \(ByteFormat.string(from: received)) / \(ByteFormat.string(from: total))"
                         : "正在连接下载服务器…")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int((fraction * 100).rounded()))%")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(NeatTheme.brandIndigo)
                        .contentTransition(.numericText())
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(NeatTheme.brandIndigo.opacity(0.08))
            )

        case .extracting:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("下载完成，正在解压并校验安装包…")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(NeatTheme.brandCyan.opacity(0.08))
            )

        case .readyToInstall:
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3)
                    .foregroundStyle(NeatTheme.brandEmerald)
                VStack(alignment: .leading, spacing: 2) {
                    Text("新版本已下载并校验就绪")
                        .font(.subheadline.weight(.semibold))
                    Text("点击「安装并重启」将自动替换当前应用并重新打开 NeatMac。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(NeatTheme.brandEmerald.opacity(0.11))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(NeatTheme.brandEmerald.opacity(0.32), lineWidth: 1)
            )

        case .installing:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("正在安装新版本并重启 NeatMac…")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(NeatTheme.brandEmerald.opacity(0.08))
            )

        case .failed(let message):
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(NeatTheme.brandAmber)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(NeatTheme.brandAmber)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(NeatTheme.brandAmber.opacity(0.10))
            )
        }
    }
}
