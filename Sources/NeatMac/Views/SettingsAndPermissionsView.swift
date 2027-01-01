import CoreImage
import CoreImage.CIFilterBuiltins
import NeatMacCore
import SwiftUI

struct SettingsAndPermissionsView: View {
    enum SettingsTab: String, CaseIterable, Identifiable {
        case appearance
        case general
        case exclusions
        case permissions
        case history
        case pro

        var id: String { rawValue }

        var title: String {
            switch self {
            case .appearance: return L10n.t("外观与主题", "Appearance")
            case .general: return L10n.t("通用设置", "General")
            case .exclusions: return L10n.t("排除列表", "Exclusions")
            case .permissions: return L10n.t("权限体检", "Permissions")
            case .history: return L10n.t("清理历史", "History")
            case .pro: return "NeatMac Pro"
            }
        }

        var systemImage: String {
            switch self {
            case .appearance: return "paintpalette.fill"
            case .general: return "slider.horizontal.3"
            case .exclusions: return "shield.lefthalf.filled"
            case .permissions: return "checkmark.shield.fill"
            case .history: return "clock.arrow.circlepath"
            case .pro: return "crown.fill"
            }
        }
    }

    @Bindable var state: AppState
    @State private var selectedTab: SettingsTab = .appearance
    @State private var licenseInput = ""
    @State private var accountInput = ""
    @Namespace private var tabNS
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    private var accent: Color {
        appearance.resolvedAccent(for: .settings)
    }

    private let gradient = NeatTheme.gradient(for: .settings)

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df
    }()

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(gradient)
                        .frame(width: 42, height: 42)
                        .shadow(color: accent.opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("设置", "Settings"))
                        .font(.title2.bold())
                    Text(L10n.t("个性化主题外观、通用偏好、排除列表、系统权限体检与清理记录。", "Customize themes, general preferences, exclusions, macOS permissions, and cleanup history."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if selectedTab == .permissions {
                    Button {
                        state.refreshSystemPermissions()
                    } label: {
                        Label(L10n.t("刷新权限状态", "Refresh Status"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                } else if selectedTab == .history && !state.cleanupHistoryRecords.isEmpty {
                    Button {
                        state.clearCleanupHistory()
                    } label: {
                        Label(L10n.t("清空历史", "Clear History"), systemImage: "trash")
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            // Segmented Tab Bar
            HStack(spacing: 4) {
                ForEach(SettingsTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        withAnimation(NeatTheme.snappySpring) {
                            selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.systemImage)
                                .font(.system(size: 12, weight: .semibold))
                            Text(tab.title)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            if tab == .permissions && (!state.fullDiskAccessStatus.isGranted || !state.photoLibraryAuthStatus.canReadPhotos) {
                                Circle()
                                    .fill(NeatTheme.brandAmber)
                                    .frame(width: 6, height: 6)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.13) : Color.white.opacity(0.92))
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.22 : 0.8), lineWidth: 0.8)
                                    )
                                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.07), radius: 5, y: 2)
                                    .matchedGeometryEffect(id: "settingsTabPill", in: tabNS)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .neatLiquidGlass(in: Capsule(), tint: Color.primary.opacity(0.03), interactive: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 14)

            // Tab Content
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch selectedTab {
                    case .appearance:
                        appearanceTabView
                    case .general:
                        generalTabView
                    case .exclusions:
                        ExclusionListView(state: state)
                    case .permissions:
                        permissionsTabView
                    case .history:
                        historyTabView
                    case .pro:
                        proTabView
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .onAppear {
            state.refreshSystemPermissions()
            accountInput = state.nowPayAccountIdentifier
            if state.openSettingsProTabOnAppear {
                selectedTab = .pro
                state.openSettingsProTabOnAppear = false
            }
            Task {
                await state.refreshNowPayProducts()
            }
        }
        .onChange(of: state.openSettingsProTabOnAppear) { _, shouldOpenPro in
            if shouldOpenPro {
                withAnimation(NeatTheme.snappySpring) {
                    selectedTab = .pro
                }
                state.openSettingsProTabOnAppear = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.refreshSystemPermissions()
            if state.lastNowPayOrder != nil && !state.hasProEntitlement {
                Task { await state.consultNowPayEntitlement(withRetry: false) }
            }
        }
        .sheet(item: $state.activeNowPayCheckout) { checkout in
            AlipayQRCodeCheckoutSheet(
                state: state,
                checkout: checkout,
                onClose: {
                    state.activeNowPayCheckout = nil
                }
            )
        }
    }

    // MARK: - 1. Appearance & Themes Tab

    private var appearanceTabView: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("主题风格", "Theme Presets"))
                            .font(.headline)
                        Text(L10n.t("选择界面主题，切换后立即生效。", "Pick an appearance theme; applies immediately."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(AppThemePreset.allCases) { preset in
                        themePresetCard(preset)
                    }
                }
            }

            // Custom App Icons
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(L10n.t("个性应用图标（App Icon）", "Custom App Icon"))
                            .font(.headline)
                        NeatProBadge()
                    }
                    Text(L10n.t("「经典星耀」免费使用；其余 5 款图标需解锁 NeatMac Pro。", "Classic Indigo is free; the other 5 icons require NeatMac Pro."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                    spacing: 10
                ) {
                    ForEach(AppIconPreset.allCases) { preset in
                        appIconCard(preset)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.t("配色与材质", "Accent & Material"))
                    .font(.headline)

                VStack(spacing: 0) {
                    // Accent Color Picker
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("界面强调色", "Accent Color"))
                                .font(.subheadline.weight(.medium))
                            Text(L10n.t("默认随左侧功能模块自动变化，也可固定为单一主色调", "Adapts to each module by default, or lock to a unified tint"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            ForEach(AppAccentChoice.allCases) { choice in
                                accentSwatchButton(choice)
                            }
                        }
                    }
                    .padding(14)

                    Divider().opacity(0.45)

                    // Liquid Glass Toggle
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(L10n.t("液态玻璃效果（Liquid Glass）", "Liquid Glass Effects"))
                                    .font(.subheadline.weight(.medium))
                                NeatBadgePill(text: "macOS", color: NeatTheme.brandCyan)
                            }
                            Text(L10n.t("在提示气泡、标签栏与控件上启用 macOS 液态玻璃质感", "Enable macOS Liquid Glass surfaces on HUDs, tabs, and controls"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $state.enableLiquidGlass)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                    .padding(14)
                }
                .neatCard(cornerRadius: 14)
            }

            // Notification Toast Style & Duration
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("通知气泡样式与时长", "Notification Banner Style"))
                            .font(.headline)
                        Text(L10n.t("自定义顶部悬浮提示样式与自动消失时长，鼠标悬停时暂停计时。", "Customize floating banner style and auto-dismiss duration; pauses on hover."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        state.statusMessage = L10n.t("通知预览：当前为「\(state.toastStylePreset.title)」风格", "Preview: \(state.toastStylePreset.title) notification style")
                    } label: {
                        Label(L10n.t("预览通知", "Preview"), systemImage: "bell.badge")
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(ToastStylePreset.allCases) { style in
                        toastStyleCard(style)
                    }
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("通知自动消失时长", "Auto-Dismiss Duration"))
                            .font(.subheadline.weight(.medium))
                        Text(L10n.t("默认 3 秒，静默计时不显示突兀倒计时数字", "Default 3s with silent timer (no distracting countdown text)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    NeatSegmentedControl(
                        options: [
                            NeatSegmentedOption(value: 2.0, title: L10n.t("2 秒", "2s")),
                            NeatSegmentedOption(value: 3.0, title: L10n.t("3 秒", "3s")),
                            NeatSegmentedOption(value: 5.0, title: L10n.t("5 秒", "5s")),
                            NeatSegmentedOption(value: 8.0, title: L10n.t("8 秒", "8s"))
                        ],
                        selection: $state.toastDurationSeconds,
                        compact: true
                    )
                }
                .padding(14)
                .neatCard(cornerRadius: 14)
            }
        }
    }

    private func toastStyleCard(_ style: ToastStylePreset) -> some View {
        let isSelected = state.toastStylePreset == style
        return Button {
            withAnimation(NeatTheme.snappySpring) {
                state.toastStylePreset = style
            }
            state.statusMessage = L10n.t("已切换通知风格为「\(style.title)」", "Notification style: \(style.title)")
        } label: {
            HStack(spacing: 10) {
                // Mini toast visual badge
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            style == .tintedPill
                                ? NeatTheme.brandCyan.opacity(0.24)
                                : (style == .elevatedCard
                                   ? (colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08))
                                   : Color.primary.opacity(0.07))
                        )
                        .frame(width: 34, height: 34)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    style == .liquidGlass || style == .tintedPill
                                        ? NeatTheme.brandCyan.opacity(0.55)
                                        : Color.primary.opacity(0.12),
                                    lineWidth: 1
                                )
                        )
                    Image(systemName: style == .liquidGlass ? "sparkles" : (style == .tintedPill ? "capsule.fill" : (style == .elevatedCard ? "rectangle.inset.filled" : "minus.circle")))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(style == .minimal ? .secondary : NeatTheme.brandCyan)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(style.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(style.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isSelected ? NeatTheme.brandCyan : Color.secondary.opacity(0.35))
            }
            .padding(11)
            .neatCard(cornerRadius: 12, isHighlighted: isSelected, accent: NeatTheme.brandCyan)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func themePresetCard(_ preset: AppThemePreset) -> some View {
        let isSelected = state.appThemePreset == preset
        let isLocked = preset.isProExclusive && !state.hasProEntitlement
        let colors = preset.previewColors

        return Button {
            withAnimation(NeatTheme.snappySpring) {
                if !state.selectThemePreset(preset) {
                    selectedTab = .pro
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                // Mini macOS window preview
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(colors[0])
                        .overlay(
                            RadialGradient(
                                colors: [colors[1].opacity(0.45), .clear],
                                center: .topTrailing,
                                startRadius: 4,
                                endRadius: 90
                            )
                        )
                        .overlay(
                            RadialGradient(
                                colors: [colors[2].opacity(0.32), .clear],
                                center: .bottomLeading,
                                startRadius: 4,
                                endRadius: 80
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                    HStack(spacing: 6) {
                        // Mini sidebar
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 3) {
                                Circle().fill(Color.red.opacity(0.8)).frame(width: 5, height: 5)
                                Circle().fill(Color.yellow.opacity(0.8)).frame(width: 5, height: 5)
                                Circle().fill(Color.green.opacity(0.8)).frame(width: 5, height: 5)
                            }
                            RoundedRectangle(cornerRadius: 3).fill(colors[1].opacity(0.65)).frame(width: 34, height: 6)
                            RoundedRectangle(cornerRadius: 3).fill((preset.isDark ? Color.white : Color.black).opacity(0.16)).frame(width: 28, height: 5)
                            RoundedRectangle(cornerRadius: 3).fill((preset.isDark ? Color.white : Color.black).opacity(0.12)).frame(width: 30, height: 5)
                            Spacer()
                        }
                        .padding(7)
                        .frame(width: 50)
                        .background((preset.isDark ? Color.white : Color.black).opacity(0.06))

                        // Mini content cards
                        VStack(alignment: .leading, spacing: 5) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(preset.cardFillColor)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(preset.cardBorderColor, lineWidth: 0.7))
                                .frame(height: 22)
                            HStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(preset.cardFillColor)
                                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(preset.cardBorderColor, lineWidth: 0.7))
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(colors[1].opacity(0.24))
                                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(colors[1].opacity(0.45), lineWidth: 0.7))
                            }
                            .frame(height: 26)
                        }
                        .padding(.vertical, 8)
                        .padding(.trailing, 8)
                    }
                }
                .frame(height: 70)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                )

                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(preset.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            if preset == .auroraGlass || preset == .dawnIvory {
                                NeatProBadge()
                            }
                        }
                        Text(preset.subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if isLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NeatTheme.brandAmber)
                    } else {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(isSelected ? colors[1] : Color.secondary.opacity(0.4))
                    }
                }
            }
            .padding(12)
            .neatCard(cornerRadius: 14, isHighlighted: isSelected, accent: colors[1])
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func appIconCard(_ preset: AppIconPreset) -> some View {
        let isSelected = state.appIconPreset == preset
        let isLocked = preset.isProExclusive && !state.hasProEntitlement
        return Button {
            withAnimation(NeatTheme.snappySpring) {
                let allowed = state.selectAppIcon(preset)
                if !allowed {
                    selectedTab = .pro
                }
            }
        } label: {
            HStack(spacing: 11) {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: AppIconManager.previewImage(for: preset))
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 44, height: 44)
                        .opacity(isLocked ? 0.85 : 1.0)
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.12), radius: 5, y: 2)

                    if isLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(3.5)
                            .background(Circle().fill(NeatTheme.brandAmber))
                            .offset(x: 2, y: 2)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(preset.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if preset.isProExclusive {
                            NeatProBadge()
                        }
                    }
                    Text(preset.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                if isLocked {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                } else {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isSelected ? accent : Color.secondary.opacity(0.35))
                }
            }
            .padding(10)
            .neatCard(cornerRadius: 13, isHighlighted: isSelected, accent: accent)
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func accentSwatchButton(_ choice: AppAccentChoice) -> some View {
        let isSelected = state.appAccentChoice == choice
        return Button {
            withAnimation(NeatTheme.snappySpring) {
                state.appAccentChoice = choice
            }
        } label: {
            ZStack {
                if choice == .dynamic {
                    Circle()
                        .fill(
                            AngularGradient(
                                colors: [NeatTheme.brandIndigo, NeatTheme.brandCyan, NeatTheme.brandEmerald, NeatTheme.brandAmber, NeatTheme.brandRose, NeatTheme.brandIndigo],
                                center: .center
                            )
                        )
                } else {
                    Circle()
                        .fill(choice.swatchColor)
                }
                if isSelected {
                    Circle()
                        .strokeBorder(Color.white, lineWidth: 2)
                        .padding(2)
                }
            }
            .frame(width: 24, height: 24)
            .shadow(color: isSelected ? choice.swatchColor.opacity(0.45) : .clear, radius: 4, y: 1)
            .scaleEffect(isSelected ? 1.12 : 1.0)
        }
        .buttonStyle(.plain)
        .help(choice.title)
    }

    // MARK: - 2. General Preferences Tab

    private var generalTabView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("通用与行为偏好", "General Behavior"))
                .font(.headline)

            VStack(spacing: 0) {
                // Language
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("界面语言 / Language", "Language / 界面语言"))
                            .font(.subheadline.weight(.medium))
                        Text(L10n.t("切换简体中文或 English，立即生效", "Switch between Simplified Chinese and English immediately"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    NeatSegmentedControl(
                        options: AppLanguage.allCases.map {
                            NeatSegmentedOption(value: $0, title: $0.displayName)
                        },
                        selection: $state.appLanguage,
                        compact: true
                    )
                }
                .padding(14)

                Divider().opacity(0.45)

                // Launch at Login
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("开机自动启动", "Launch at Login"))
                            .font(.subheadline.weight(.medium))
                        Text(L10n.t("随 macOS 登录自动在菜单栏运行，持续守护废纸篓残留提醒", "Start automatically in the menu bar on login for Trash Monitor"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if state.launchAtLoginStatus == .requiresApproval {
                        Button(L10n.t("在系统设置中批准", "Approve in Settings")) {
                            SystemPermissionsService.openLoginItemsSettings()
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                    }
                    Toggle("", isOn: Binding(
                        get: { state.launchAtLoginStatus.isEnabled },
                        set: { enabled in state.setLaunchAtLogin(enabled) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
                .padding(14)

                Divider().opacity(0.45)

                // Trash Monitor
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("应用废纸篓监控", "App Trash Monitor"))
                            .font(.subheadline.weight(.medium))
                        Text(L10n.t("将 .app 移到废纸篓时，提醒清理关联残留文件", "Notify to remove leftover files when an app is moved to Trash"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $state.isTrashMonitorEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                .padding(14)

                Divider().opacity(0.45)

                // Default Deletion Mode
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("默认删除方式", "Default Deletion Mode"))
                            .font(.subheadline.weight(.medium))
                        Text(L10n.t("推荐保持「移到废纸篓」，误删随时可恢复", "Recommended: Move to Trash for safe recovery"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    DeletionModeBar(mode: $state.deletionMode, compact: true)
                }
                .padding(14)
            }
            .neatCard(cornerRadius: 14)
        }
    }

    // MARK: - 3. Permissions Tab

    private var permissionsTabView: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("macOS 系统授权状态", "macOS System Permissions"))
                    .font(.headline)
                Text(L10n.t("所有权限均按需使用，NeatMac 严格遵循最小权限原则并保护系统与个人核心目录。", "Permissions are requested only when needed and strictly respect macOS safety boundaries."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                permissionCard(
                    title: L10n.t("完全磁盘访问权限", "Full Disk Access"),
                    subtitle: state.fullDiskAccessStatus.isGranted
                        ? L10n.t("已生效，可完整扫描系统缓存、废纸篓与应用残留。", "Active for scanning protected caches, Trash, and app leftovers.")
                        : L10n.t("macOS 禁止应用通过密码弹窗自动开启此权限。点下方按钮将自动清理旧记录、打开系统设置并定位 NeatMac，勾选后点「立即重启」即可生效。", "macOS requires toggling this in System Settings. Click below to clear stale records, open Settings, and locate NeatMac."),
                    icon: "internaldrive.fill",
                    isOK: state.fullDiskAccessStatus.isGranted,
                    statusText: state.fullDiskAccessStatus.isGranted
                        ? L10n.t("已授权", "Granted")
                        : L10n.t("建议开启", "Recommended"),
                    actionTitle: state.fullDiskAccessStatus.isGranted
                        ? L10n.t("打开设置", "Open Settings")
                        : L10n.t("修复并开启", "Fix & Open"),
                    secondaryActionTitle: state.fullDiskAccessStatus.isGranted ? nil : L10n.t("立即重启", "Relaunch"),
                    secondaryAction: {
                        SystemPermissionsService.relaunchApplication()
                    }
                ) {
                    if state.fullDiskAccessStatus.isGranted {
                        SystemPermissionsService.openFullDiskAccessSettings()
                    } else {
                        SystemPermissionsService.resetFullDiskAccessAndOpenSettings()
                        state.statusMessage = L10n.t("已打开系统设置并定位 NeatMac，勾选开关后点「立即重启」即可生效", "Opened System Settings and located NeatMac. Toggle it on, then click Relaunch.")
                    }
                }

                permissionCard(
                    title: L10n.t("系统照片图库权限", "Photos Library Access"),
                    subtitle: L10n.t("用于读取 Apple 照片与 iCloud 缩略图，并在确认后移入最近删除。", "Used to read Apple Photos / iCloud thumbnails and move selected items to Recently Deleted."),
                    icon: "photo.on.rectangle.angled",
                    isOK: state.photoLibraryAuthStatus.canReadPhotos,
                    statusText: state.photoLibraryAuthStatus.canReadPhotos
                        ? L10n.t("已授权", "Granted")
                        : L10n.t("未授权", "Not Granted"),
                    actionTitle: state.photoLibraryAuthStatus == .notDetermined
                        ? L10n.t("请求授权", "Request Access")
                        : L10n.t("打开设置", "Open Settings")
                ) {
                    if state.photoLibraryAuthStatus == .notDetermined {
                        Task { await state.requestPhotoLibraryPermission() }
                    } else {
                        SystemPermissionsService.openPhotosPrivacySettings()
                    }
                }
            }
        }
    }

    private func permissionCard(
        title: String,
        subtitle: String,
        icon: String,
        isOK: Bool,
        statusText: String,
        actionTitle: String,
        secondaryActionTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let tint = isOK ? NeatTheme.brandEmerald : NeatTheme.brandAmber
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(tint.opacity(0.14))
                        .frame(width: 32, height: 32)
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                NeatBadgePill(text: statusText, color: tint)
            }
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                Spacer()
                if let secondaryActionTitle, let secondaryAction {
                    Button(secondaryActionTitle, action: secondaryAction)
                        .buttonStyle(NeatSecondaryButtonStyle())
                }
                Button(actionTitle, action: action)
                    .buttonStyle(NeatSecondaryButtonStyle())
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, minHeight: 146, alignment: .leading)
        .neatCard(cornerRadius: 14, isHighlighted: !isOK, accent: NeatTheme.brandAmber)
    }

    // MARK: - 4. Cleanup History Tab

    private var historyTabView: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Summary Banner Card
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NeatTheme.brandEmerald.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(NeatTheme.brandEmerald)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("累计释放空间", "Total Space Reclaimed"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(ByteFormat.string(from: state.totalCumulativeFreedBytes))
                        .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(NeatTheme.brandEmerald)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(L10n.t("清理次数", "Sessions"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(state.cleanupHistoryRecords.count)")
                        .font(.title2.bold().monospacedDigit())
                }
            }
            .padding(16)
            .neatCard(cornerRadius: 14)

            if state.cleanupHistoryRecords.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(.secondary)
                    Text(L10n.t("暂无清理记录。完成任意一次清理后，此处会记录释放体积与文件摘要，方便随时回查。", "No cleanup history yet. Completed cleanups will be logged here for auditing."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .neatCard(cornerRadius: 14)
            } else {
                VStack(spacing: 8) {
                    ForEach(state.cleanupHistoryRecords.prefix(40)) { record in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(NeatTheme.brandEmerald)
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(record.category)
                                        .font(.subheadline.weight(.semibold))
                                    NeatBadgePill(text: record.modeTitle, color: NeatTheme.brandIndigo)
                                    Text(Self.dateFormatter.string(from: record.date))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                if !record.sampleItems.isEmpty {
                                    Text(record.sampleItems.prefix(4).joined(separator: "、") + (record.itemCount > 4 ? " …" : ""))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text(ByteFormat.string(from: record.freedBytes))
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(NeatTheme.brandEmerald)
                                Text(L10n.t("\(record.itemCount) 项", "\(record.itemCount) items"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(12)
                        .neatCard(cornerRadius: 12)
                    }
                }
            }
        }
    }

    // MARK: - 5. NeatMac Pro Tab

    private var proTabView: some View {
        let license = state.proLicenseState
        let nowPay = state.nowPayEntitlement
        let hasPro = state.hasProEntitlement
        let goldGradient = LinearGradient(
            colors: [Color(red: 0.98, green: 0.72, blue: 0.18), Color(red: 0.90, green: 0.45, blue: 0.12)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let alipayGradient = LinearGradient(
            colors: [Color(red: 0.09, green: 0.47, blue: 1.0), Color(red: 0.02, green: 0.71, blue: 0.83)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        return VStack(alignment: .leading, spacing: 14) {
            if state.requiresOnlineProReverification {
                HStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(NeatTheme.brandAmber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("离线已超过 14 天，请联网验证激活状态", "Offline for over 14 days — reconnect to verify"))
                            .font(.subheadline.weight(.semibold))
                        Text(L10n.t("NeatMac 每 7 天静默同步一次权益，离线超过 14 天需联网确认后恢复 Pro 权益。", "NeatMac syncs status silently every 7 days and requires online verification after 14 days offline."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await state.consultNowPayEntitlement(withRetry: false) }
                    } label: {
                        Label(L10n.t("立即联网验证", "Verify Now"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(gradient: alipayGradient))
                    .disabled(state.isConsultingNowPay)
                }
                .padding(14)
                .neatCard(cornerRadius: 14, isHighlighted: true, accent: NeatTheme.brandAmber)
            }

            // Unified Status Banner (cleanly embeds pending-icon context without double stacked boxes)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(hasPro ? goldGradient : alipayGradient)
                            .frame(width: 44, height: 44)
                            .shadow(color: (hasPro ? NeatTheme.brandAmber : NeatTheme.brandBlue).opacity(0.32), radius: 8, y: 3)
                        if !hasPro, let pendingIcon = state.pendingAppIconPresetAfterPurchase {
                            Image(nsImage: AppIconManager.previewImage(for: pendingIcon))
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 44, height: 44)
                        } else {
                            Image(systemName: hasPro ? "crown.fill" : "sparkles")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(hasPro
                                 ? L10n.t("NeatMac Pro 已解锁", "NeatMac Pro Unlocked")
                                 : (state.pendingAppIconPresetAfterPurchase != nil
                                    ? L10n.t("解锁后将自动切换为「\(state.pendingAppIconPresetAfterPurchase!.title)」图标", "Will switch to \(state.pendingAppIconPresetAfterPurchase!.title) once unlocked")
                                    : L10n.t("升级 NeatMac Pro", "Upgrade to NeatMac Pro")))
                                .font(.headline)
                            NeatProBadge()
                        }

                        if nowPay.isCurrentlyValid {
                            let planLabel = nowPay.activePlan == "lifetime"
                                ? L10n.t("终身版 · 最多支持 3 台 Mac", "Lifetime · Up to 3 Macs")
                                : L10n.t("订阅版 · 有效期至 \(nowPay.formattedValidUntil ?? "—")", "Subscription · Valid until \(nowPay.formattedValidUntil ?? "—")")
                            Text(planLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if license.isActivated {
                            let planTitle = license.plan?.displayTitle ?? "Pro"
                            let expirySuffix: String = {
                                if let exp = license.expiresAt {
                                    let df = DateFormatter()
                                    df.dateFormat = "yyyy-MM-dd"
                                    return " · 有效期至 \(df.string(from: exp))"
                                }
                                return " · 永久有效"
                            }()
                            Text(L10n.t("\(planTitle)\(expirySuffix) · 授权码 \(license.maskedKey ?? "••••")", "\(planTitle)\(expirySuffix) · Key \(license.maskedKey ?? "••••")"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(L10n.t("解锁专属主题、个性应用图标、AI 智能选片、多图并排对比与一键批量更新，其余清理与工具免费使用。", "Unlock Pro themes, custom app icons, AI photo selection, multi-photo compare, and batch app updates. All other cleaning tools remain free."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack(spacing: 6) {
                            Text(L10n.t("设备 ID：", "Device ID:"))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            Text(state.nowPayBuyerID)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(state.nowPayBuyerID, forType: .string)
                                state.statusMessage = L10n.t("已复制设备 ID", "Copied Device ID")
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(L10n.t("复制设备 ID", "Copy Device ID"))
                        }
                        .padding(.top, 1)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 6) {
                        Button {
                            Task { await state.consultNowPayEntitlement(withRetry: true) }
                        } label: {
                            HStack(spacing: 5) {
                                if state.isConsultingNowPay {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                }
                                Text(state.lastNowPayOrder != nil && !hasPro
                                     ? L10n.t("我已完成支付", "Verify Payment")
                                     : L10n.t("刷新状态", "Refresh"))
                            }
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                        .disabled(state.isConsultingNowPay)

                        if license.isActivated {
                            Button(L10n.t("退出授权码", "Deactivate")) {
                                withAnimation(NeatTheme.snappySpring) {
                                    state.deactivateProLicense()
                                    licenseInput = ""
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
            .neatCard(cornerRadius: 14, isHighlighted: true, accent: hasPro ? NeatTheme.brandAmber : NeatTheme.brandBlue)

            // Alipay Purchase Plans
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(L10n.t("选择方案", "Choose a Plan"))
                                .font(.headline)
                            NeatBadgePill(text: L10n.t("支付宝支付", "Alipay"), color: NeatTheme.brandBlue)
                        }
                        Text(L10n.t("支持手机支付宝扫码付款，一份购买最多可在 3 台 Mac 上使用。", "Pay via Alipay QR scan. Each purchase covers up to 3 Macs."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await state.refreshNowPayProducts() }
                    } label: {
                        Label(L10n.t("刷新", "Reload"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                    .disabled(state.isLoadingNowPayProducts)
                }

                if let err = state.nowPayErrorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(NeatTheme.brandAmber)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Spacer()
                        Button(L10n.t("重试", "Retry")) {
                            Task { await state.refreshNowPayProducts() }
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                    }
                    .padding(12)
                    .neatCard(cornerRadius: 12, isHighlighted: true, accent: NeatTheme.brandAmber)
                }

                if state.isLoadingNowPayProducts && state.nowPayProducts.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(L10n.t("正在加载方案信息…", "Loading plans…"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .neatCard(cornerRadius: 14)
                } else if state.nowPayProducts.isEmpty {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L10n.t("暂时无法获取方案信息", "Unable to load plans"))
                                .font(.subheadline.weight(.semibold))
                            Text(L10n.t("请检查网络连接后重试。", "Please check your internet connection and try again."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L10n.t("重试", "Retry")) {
                            Task { await state.refreshNowPayProducts() }
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                    }
                    .padding(14)
                    .neatCard(cornerRadius: 14)
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(state.nowPayProducts.filter { $0.plan != "quota" }) { product in
                            nowPayProductCard(product, alipayGradient: alipayGradient)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                // Multi-Device Sharing & Seat Management (Max 3 Macs)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("多设备共享（最多 3 台 Mac）", "Multi-Mac Sharing (Up to 3 Macs)"))
                                .font(.subheadline.weight(.semibold))
                            Text(L10n.t("默认绑定当前 Mac；填写相同邮箱或手机号，可在最多 3 台 Mac 上共享同一份 Pro。", "Bound to this Mac by default. Enter the same email or phone on up to 3 Macs to share Pro."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        let boundCount = nowPay.boundDevices?.count ?? (nowPay.isCurrentlyValid ? 1 : 0)
                        let maxCount = nowPay.maxDevices ?? 3
                        NeatBadgePill(
                            text: "\(boundCount) / \(maxCount) 台",
                            color: nowPay.deviceLimitExceeded == true ? NeatTheme.brandCoral : NeatTheme.brandCyan
                        )
                    }

                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "person.crop.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField(L10n.t("可选：输入邮箱或手机号用于多台 Mac 同步", "Optional: email or phone to sync across Macs"), text: $accountInput)
                                .textFieldStyle(.plain)
                                .font(.subheadline)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(appearance.theme.inputFillColor))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1))

                        Button(L10n.t("保存并同步", "Save & Sync")) {
                            state.nowPayAccountIdentifier = accountInput
                            Task { await state.consultNowPayEntitlement(withRetry: false) }
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                    }

                    if let devices = nowPay.boundDevices, !devices.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(devices) { dev in
                                let isCurrentMac = dev.deviceId == state.nowPayDeviceID
                                HStack(spacing: 8) {
                                    Image(systemName: "laptopcomputer")
                                        .font(.caption)
                                        .foregroundStyle(isCurrentMac ? NeatTheme.brandEmerald : .secondary)
                                    Text(dev.deviceName)
                                        .font(.caption.weight(.medium))
                                    if isCurrentMac {
                                        NeatBadgePill(text: L10n.t("本机", "This Mac"), color: NeatTheme.brandEmerald)
                                    }
                                    Spacer()
                                    Button(L10n.t("解绑", "Unbind")) {
                                        Task { await state.unbindNowPayDevice(deviceId: dev.deviceId) }
                                    }
                                    .font(.caption)
                                    .buttonStyle(NeatSecondaryButtonStyle())
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(colorScheme == .dark ? Color.white.opacity(0.035) : Color.black.opacity(0.025))
                                )
                            }
                        }
                    }
                }
                .padding(14)
                .neatCard(cornerRadius: 14, isHighlighted: nowPay.deviceLimitExceeded == true, accent: NeatTheme.brandCoral)
            }

            // Activation Key Form
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.t("兑换激活码", "Redeem License Key"))
                    .font(.headline)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        HStack(spacing: 7) {
                            Image(systemName: "key.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(NeatTheme.brandAmber)
                            TextField(
                                L10n.t("输入激活码", "Enter license key"),
                                text: $licenseInput
                            )
                            .textFieldStyle(.plain)
                            .font(.subheadline.monospaced())
                        }
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(appearance.theme.inputFillColor)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1)
                        )

                        Button(L10n.t("激活", "Activate")) {
                            let ok = state.activateProLicense(code: licenseInput)
                            if ok {
                                licenseInput = ""
                            }
                        }
                        .buttonStyle(NeatPrimaryButtonStyle(gradient: goldGradient))
                        .disabled(licenseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(14)
                .neatCard(cornerRadius: 14)
            }

            // Pro Features Matrix
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.t("Pro 权益说明", "What's Included"))
                    .font(.headline)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    proBenefitCard(
                        icon: "app.badge.checkmark.fill",
                        color: NeatTheme.brandBlue,
                        title: L10n.t("个性应用图标", "Custom App Icons"),
                        detail: L10n.t("解锁全部 6 款高清应用图标，随时切换程序坞与窗口外观。", "Unlock all 6 high-resolution macOS app icons for your Dock and window.")
                    )
                    proBenefitCard(
                        icon: "sparkles.rectangle.stack",
                        color: NeatTheme.accent(for: .photoCleaner),
                        title: L10n.t("AI 智能选片", "AI Photo Selection"),
                        detail: L10n.t("调用视觉模型对比连拍照片的表情、眼神与构图，挑出最佳一张。", "Use vision models to compare expressions, focus, and framing to pick the best shot.")
                    )
                    proBenefitCard(
                        icon: "square.grid.2x2.fill",
                        color: NeatTheme.brandViolet,
                        title: L10n.t("多图并排对比", "Multi-Photo Compare"),
                        detail: L10n.t("同屏对比 2～4 张相似照片，支持同步缩放与单张独立放大。", "Compare 2–4 similar shots side by side with synced zoom and independent pan.")
                    )
                    proBenefitCard(
                        icon: "arrow.down.circle.fill",
                        color: NeatTheme.brandEmerald,
                        title: L10n.t("一键批量更新", "Batch Package Updates"),
                        detail: L10n.t("跨 Homebrew、npm、pip 等 11 个包管理器一键更新全部过期软件。", "Update outdated packages across Homebrew, npm, pip, and 8 more managers in one click.")
                    )
                }
            }
        }
    }

    private func nowPayProductCard(_ product: NowPayProductInfo, alipayGradient: LinearGradient) -> some View {
        let isLifetime = product.plan == "lifetime"
        let isCurrentPlan = state.nowPayEntitlement.isCurrentlyValid && state.nowPayEntitlement.activeProductId == product.outProductId

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill((isLifetime ? NeatTheme.brandAmber : NeatTheme.brandCyan).opacity(0.16))
                        .frame(width: 30, height: 30)
                    Image(systemName: isLifetime ? "crown.fill" : "calendar.badge.clock")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(isLifetime ? NeatTheme.brandAmber : NeatTheme.brandCyan)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(product.title)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Text(isLifetime ? L10n.t("一次买断 · 永久有效", "One-time purchase · Lifetime") : L10n.t("按需选择周期 · 到期不自动扣费", "Flexible duration · No auto-renewal"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if isCurrentPlan {
                    NeatBadgePill(text: L10n.t("当前方案", "Active"), color: NeatTheme.brandEmerald)
                }
            }

            if isLifetime {
                VStack(alignment: .leading, spacing: 5) {
                    Label(L10n.t("一次付费，永久解锁全部 Pro 权益", "Pay once, unlock Pro forever"), systemImage: "checkmark.circle.fill")
                    Label(L10n.t("最多支持 3 台 Mac 同时使用", "Use across up to 3 Macs"), systemImage: "checkmark.circle.fill")
                    Label(L10n.t("包含后续全部 Pro 版本更新", "Includes future Pro updates"), systemImage: "checkmark.circle.fill")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 2)
            }

            Spacer(minLength: 0)

            VStack(spacing: 6) {
                ForEach(product.skus) { sku in
                    let displaySkuTitle: String = {
                        // Prefer exact Alipay SKU title + duration whenever provided by Alipay
                        if !sku.title.hasPrefix("档位 ") {
                            if let dur = sku.durationLabel, !dur.isEmpty, !sku.title.contains(dur) {
                                return "\(sku.title)（\(dur)）"
                            }
                            return sku.title
                        }
                        if isLifetime {
                            return L10n.t("终身买断（最多 3 台 Mac）", "Lifetime · Up to 3 Macs")
                        }
                        if let dur = sku.durationLabel, !dur.isEmpty {
                            return L10n.t("时长包（\(dur)）", "Pass (\(dur))")
                        }
                        if let days = sku.durationDays {
                            if days <= 7 { return L10n.t("周付（1 周）", "Weekly (7 days)") }
                            if days <= 31 { return L10n.t("月付（1 个月）", "Monthly (30 days)") }
                            return L10n.t("年付（1 年）", "Annual (365 days)")
                        }
                        if let priceVal = Double(sku.priceYuan) {
                            let sortedPrices = product.skus.compactMap { Double($0.priceYuan) }.sorted()
                            if priceVal <= 3 {
                                return L10n.t("限时特价", "Special Offer")
                            } else if sortedPrices.count == 2, let lowest = sortedPrices.first, abs(priceVal - lowest) < 0.01 {
                                return L10n.t("月付（1 个月）", "Monthly (30 days)")
                            } else if priceVal <= 30 {
                                return L10n.t("月付（1 个月）", "Monthly (30 days)")
                            } else {
                                return L10n.t("年付（1 年）", "Annual (365 days)")
                            }
                        }
                        return sku.title
                    }()

                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(displaySkuTitle)
                                .font(.caption.weight(.semibold))
                            Text("¥\(sku.priceYuan)")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(isLifetime ? NeatTheme.brandAmber : NeatTheme.brandBlue)
                        }
                        Spacer()
                        Button {
                            Task { await state.startNowPayPurchase(product: product, sku: sku, displaySkuTitle: displaySkuTitle) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "qrcode.viewfinder")
                                Text(L10n.t("支付宝支付", "Alipay"))
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(NeatPrimaryButtonStyle(gradient: alipayGradient))
                        .disabled(!product.isEnabled || state.isCreatingNowPayOrder)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.black.opacity(0.03))
                    )
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .neatCard(cornerRadius: 14, isHighlighted: isCurrentPlan, accent: isLifetime ? NeatTheme.brandAmber : NeatTheme.brandCyan)
    }

    private func proBenefitCard(icon: String, color: Color, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(color.opacity(0.15))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(color)
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                NeatProBadge()
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neatCard(cornerRadius: 13)
    }
}

// MARK: - Native Alipay QR Code Checkout Sheet (with Auto-Polling Entitlement Check)

private struct AlipayQRCodeCheckoutSheet: View {
    @Bindable var state: AppState
    let checkout: AppState.ActiveNowPayCheckout
    let onClose: () -> Void

    @State private var isPaidVerified = false
    @Environment(\.colorScheme) private var colorScheme

    private let alipayGradient = LinearGradient(
        colors: [Color(red: 0.09, green: 0.47, blue: 1.0), Color(red: 0.02, green: 0.71, blue: 0.83)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        VStack(spacing: 18) {
            // Header
            HStack {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(alipayGradient)
                            .frame(width: 34, height: 34)
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("支付宝扫码支付", "Pay with Alipay QR"))
                            .font(.headline)
                        Text(checkout.productTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }

            if isPaidVerified {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(NeatTheme.brandEmerald)
                    Text(L10n.t("已解锁 NeatMac Pro", "NeatMac Pro Unlocked"))
                        .font(.title3.bold())
                    Text(L10n.t("已解锁全部 Pro 专属权益，窗口即将自动关闭。", "All Pro features are now unlocked."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(height: 240)
            } else {
                // Price & SKU summary
                VStack(spacing: 4) {
                    if !checkout.priceYuan.isEmpty {
                        Text("¥\(checkout.priceYuan)")
                            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(NeatTheme.brandBlue)
                    }
                    if !checkout.skuTitle.isEmpty {
                        Text(checkout.skuTitle)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                // Native Scannable QR Code
                if let qrImage = Self.generateQRCode(from: checkout.order.scannableURL) {
                    Image(nsImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 210, height: 210)
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.white)
                                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 14, y: 6)
                        )
                }

                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text(L10n.t("请打开手机支付宝「扫一扫」直达确认订单页，支付后将自动识别", "Scan with Alipay on your phone to pay directly — unlocks automatically"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let expire = checkout.order.expireTime, !expire.isEmpty {
                        Text(L10n.t("二维码有效期至 \(expire)", "Valid until \(expire)"))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            // Action Buttons
            HStack(spacing: 10) {
                if let webURL = checkout.order.webBrowserURL {
                    Button {
                        NSWorkspace.shared.open(webURL)
                    } label: {
                        Label(L10n.t("在浏览器打开", "Open in Browser"), systemImage: "safari")
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                }

                Spacer()

                Button {
                    Task {
                        await state.consultNowPayEntitlement(withRetry: false)
                        if state.hasProEntitlement {
                            withAnimation(NeatTheme.snappySpring) {
                                isPaidVerified = true
                            }
                            try? await Task.sleep(nanoseconds: 1_400_000_000)
                            onClose()
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if state.isConsultingNowPay {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "checkmark.shield.fill")
                        }
                        Text(L10n.t("我已完成支付 · 立即校验", "Verify Payment"))
                    }
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: alipayGradient))
                .disabled(state.isConsultingNowPay || isPaidVerified)
            }
        }
        .padding(22)
        .frame(width: 420)
        .task(id: checkout.id) {
            // Auto-poll entitlement every 3 seconds while QR checkout sheet is open
            for _ in 0..<120 {
                if Task.isCancelled || isPaidVerified { break }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if Task.isCancelled || isPaidVerified { break }
                await state.consultNowPayEntitlement(withRetry: false)
                if state.hasProEntitlement {
                    withAnimation(NeatTheme.snappySpring) {
                        isPaidVerified = true
                    }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    onClose()
                    break
                }
            }
        }
    }

    private static func generateQRCode(from text: String) -> NSImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: 210, height: 210))
    }
}
