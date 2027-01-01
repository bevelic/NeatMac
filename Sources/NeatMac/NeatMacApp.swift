import AppKit
import NeatMacCore
import SwiftUI

final class NeatMacAppDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        onTerminate?()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in menu bar when trash monitor, Pure Paste, or Keep Awake is active
        let trashKey = "NeatMac.isTrashMonitorEnabled"
        let trashEnabled = UserDefaults.standard.object(forKey: trashKey) == nil
            ? true
            : UserDefaults.standard.bool(forKey: trashKey)
        let purePasteEnabled = UserDefaults.standard.bool(forKey: AppState.purePasteEnabledKey)
        let keepAwakeActive = UserDefaults.standard.bool(forKey: AppState.keepAwakeActiveKey)
        return !(trashEnabled || purePasteEnabled || keepAwakeActive)
    }
}

@main
struct NeatMacApp: App {
    @NSApplicationDelegateAdaptor(NeatMacAppDelegate.self) private var appDelegate
    @State private var appState = AppState()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("NeatMac", id: "main") {
            ContentView(state: appState)
                .frame(minWidth: 1220, minHeight: 740)
                .preferredColorScheme(appState.appThemePreset.colorScheme)
                .environment(\.neatAppearance, appState.neatAppearance)
                .onAppear {
                    AppIconManager.apply(appState.appIconPreset)
                    let stateRef = appState
                    appDelegate.onTerminate = { [weak stateRef] in
                        stateRef?.stopBackgroundServicesOnTerminate()
                    }
                }
        }
        .defaultSize(width: 1280, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(L10n.t("设置…", "Settings…")) {
                    withAnimation(NeatTheme.snappySpring) {
                        appState.selectedSection = .settings
                    }
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }

        MenuBarExtra("NeatMac", systemImage: (appState.isTrashMonitorEnabled || appState.purePasteConfig.isEnabled || appState.keepAwakeState.isActive) ? "sparkles" : "sparkle") {
            MenuBarWidgetView(
                state: appState,
                onOpenMain: {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                },
                onOpenPurePaste: {
                    appState.selectedSection = .purePaste
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                },
                onOpenKeepAwake: {
                    appState.selectedSection = .keepAwake
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                },
                onSmartScan: {
                    appState.selectedSection = .overview
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                    Task { await appState.runSmartScan() }
                }
            )
            .preferredColorScheme(appState.appThemePreset.colorScheme)
            .environment(\.neatAppearance, appState.neatAppearance)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarWidgetView: View {
    @Bindable var state: AppState
    let onOpenMain: () -> Void
    let onOpenPurePaste: () -> Void
    let onOpenKeepAwake: () -> Void
    let onSmartScan: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isRefreshing = false
    @State private var isRefreshHovered = false
    @State private var isQuitHovered = false
    @State private var isBroomHovered = false
    @State private var hoveredPurePasteHint: String? = nil

    // Modern muted palette: crisp legibility without harsh neon glare
    private let skyAccent = Color(red: 0.34, green: 0.58, blue: 0.96)
    private let mintAccent = Color(red: 0.22, green: 0.74, blue: 0.68)
    private let amberAccent = Color(red: 0.90, green: 0.62, blue: 0.28)
    private let violetAccent = Color(red: 0.58, green: 0.54, blue: 0.92)
    private let emeraldAccent = Color(red: 0.26, green: 0.78, blue: 0.56)
    private let roseAccent = Color(red: 0.90, green: 0.45, blue: 0.45)

    private var activeGuardCount: Int {
        (state.isTrashMonitorEnabled ? 1 : 0)
            + (state.purePasteConfig.isEnabled ? 1 : 0)
            + (state.keepAwakeState.isActive ? 1 : 0)
    }

    private var popoverTintOverlay: some View {
        ZStack {
            if colorScheme == .dark {
                Color(red: 0.075, green: 0.09, blue: 0.125).opacity(0.72)
                RadialGradient(
                    colors: [skyAccent.opacity(0.14), Color.clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 240
                )
            } else {
                Color(red: 0.96, green: 0.97, blue: 0.99).opacity(0.76)
                RadialGradient(
                    colors: [skyAccent.opacity(0.08), Color.clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 240
                )
            }
        }
        .ignoresSafeArea()
    }

    private var glassCardTint: Color {
        colorScheme == .dark ? Color.black.opacity(0.22) : Color.white.opacity(0.45)
    }

    private var glassBorder: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(colorScheme == .dark ? 0.28 : 0.92),
                Color.white.opacity(colorScheme == .dark ? 0.06 : 0.30)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var subtleSeparator: Color {
        colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
    }

    private var secondaryInk: Color {
        colorScheme == .dark ? Color.white.opacity(0.68) : Color.black.opacity(0.58)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // MARK: Compact Header
            HStack(spacing: 9) {
                Image(nsImage: AppIconManager.previewImage(for: state.appIconPreset))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 24, height: 24)
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.08), radius: 3, y: 1)

                Text("NeatMac")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))

                if activeGuardCount > 0 {
                    Circle()
                        .fill(emeraldAccent)
                        .frame(width: 5.5, height: 5.5)
                }

                Spacer(minLength: 6)

                HStack(spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            isRefreshing = true
                        }
                        state.refreshSystemMetrics()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            isRefreshing = false
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isRefreshHovered ? skyAccent : skyAccent.opacity(0.85))
                            .rotationEffect(.degrees(isRefreshing ? 360 : (isRefreshHovered ? 24 : 0)))
                            .frame(width: 26, height: 26)
                            .neatLiquidGlass(
                                in: Circle(),
                                tint: skyAccent.opacity(isRefreshHovered ? 0.18 : 0.08),
                                interactive: true
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        skyAccent.opacity(isRefreshHovered ? 0.38 : 0.16),
                                        lineWidth: 0.7
                                    )
                            )
                    }
                    .buttonStyle(MenuTactileButtonStyle(hoverScale: 1.08))
                    .onHover { hovered in
                        withAnimation(NeatTheme.snappySpring) { isRefreshHovered = hovered }
                    }
                    .help(L10n.t("刷新", "Refresh"))

                    Button {
                        NSApp.terminate(nil)
                    } label: {
                        Image(systemName: "power")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isQuitHovered ? roseAccent : roseAccent.opacity(0.78))
                            .frame(width: 26, height: 26)
                            .neatLiquidGlass(
                                in: Circle(),
                                tint: roseAccent.opacity(isQuitHovered ? 0.20 : 0.08),
                                interactive: true
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        roseAccent.opacity(isQuitHovered ? 0.42 : 0.16),
                                        lineWidth: 0.7
                                    )
                            )
                    }
                    .buttonStyle(MenuTactileButtonStyle(hoverScale: 1.08))
                    .onHover { hovered in
                        withAnimation(NeatTheme.snappySpring) { isQuitHovered = hovered }
                    }
                    .help(L10n.t("退出 NeatMac", "Quit NeatMac"))
                }
            }
            .padding(.horizontal, 2)

            // MARK: System Metrics Glass Card
            if let m = state.systemMetrics {
                VStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            HStack(spacing: 5) {
                                Image(systemName: "internaldrive")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(skyAccent)
                                Text(L10n.t("磁盘可用", "Disk Free"))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(secondaryInk)
                            }
                            Spacer()
                            HStack(spacing: 3) {
                                Text(ByteFormat.string(from: m.disk.availableBytes))
                                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                                Text("/ \(ByteFormat.string(from: m.disk.totalBytes))")
                                    .font(.system(size: 10.5, design: .rounded).monospacedDigit())
                                    .foregroundStyle(secondaryInk)
                            }
                        }

                        GeometryReader { geo in
                            let ratio = min(max(m.disk.usedFraction, 0.02), 1.0)
                            let barGradient: LinearGradient = m.disk.usedFraction > 0.85
                                ? LinearGradient(colors: [amberAccent, Color(red: 0.90, green: 0.42, blue: 0.38)], startPoint: .leading, endPoint: .trailing)
                                : LinearGradient(colors: [skyAccent, mintAccent], startPoint: .leading, endPoint: .trailing)
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07))
                                Capsule()
                                    .fill(barGradient)
                                    .frame(width: geo.size.width * ratio)
                            }
                        }
                        .frame(height: 4.5)
                    }

                    Rectangle()
                        .fill(subtleSeparator)
                        .frame(height: 0.75)

                    HStack(spacing: 12) {
                        memoryMetricColumn(fraction: m.memory.usedFraction)

                        Rectangle()
                            .fill(subtleSeparator)
                            .frame(width: 0.75, height: 24)

                        compactMetricColumn(
                            icon: "cpu",
                            title: "CPU",
                            fraction: m.cpuUsageFraction,
                            tint: emeraldAccent
                        )
                    }

                    if let feedback = state.memoryReclaimFeedback {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(emeraldAccent)
                            Text(feedback)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.88))
                            Spacer()
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .neatLiquidGlass(
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                    tint: glassCardTint
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(glassBorder, lineWidth: 0.75)
                )
            }

            // MARK: Controls Glass Card
            VStack(spacing: 0) {
                guardToggleRow(
                    icon: "cup.and.saucer.fill",
                    iconTint: amberAccent,
                    title: L10n.t("保持唤醒", "Keep Awake"),
                    subtitle: keepAwakeSubtitle,
                    isOn: Binding(
                        get: { state.keepAwakeState.isActive },
                        set: { state.toggleKeepAwake($0) }
                    )
                )

                HStack(spacing: 5) {
                    ForEach(KeepAwakeDurationPreset.menuBarPresets) { preset in
                        let minutes: Int = {
                            switch preset {
                            case .indefinite: return 0
                            case .minutes(let m): return m
                            }
                        }()
                        let isSelected = state.keepAwakeState.isActive && state.keepAwakeConfig.defaultDurationMinutes == minutes
                        Button {
                            state.activateKeepAwake(durationMinutes: minutes)
                        } label: {
                            Text(preset.shortLabel)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(isSelected ? .white : .primary.opacity(0.86))
                                .frame(minWidth: 29, minHeight: 22)
                                .padding(.horizontal, 4)
                                .background(
                                    Capsule()
                                        .fill(isSelected
                                              ? amberAccent
                                              : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)))
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            isSelected ? Color.white.opacity(0.28) : Color.white.opacity(colorScheme == .dark ? 0.12 : 0.45),
                                            lineWidth: 0.65
                                        )
                                )
                        }
                        .buttonStyle(MenuTactileButtonStyle(hoverScale: 1.07))
                    }

                    Spacer(minLength: 0)

                    menuGearButton(helpText: L10n.t("保持唤醒设置", "Keep Awake Settings"), action: onOpenKeepAwake)
                }
                .padding(.horizontal, 11)
                .padding(.bottom, 9)
                .padding(.top, 1)

                Rectangle()
                    .fill(subtleSeparator)
                    .frame(height: 0.75)
                    .padding(.horizontal, 11)

                // Pure Paste compact single-row with icon-only actions + instant hover hint
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(state.purePasteConfig.isEnabled
                                  ? mintAccent.opacity(colorScheme == .dark ? 0.18 : 0.14)
                                  : (colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.045)))
                            .frame(width: 26, height: 26)
                        Image(systemName: "doc.plaintext.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(state.purePasteConfig.isEnabled ? mintAccent : .secondary)
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(L10n.t("纯净粘贴", "Pure Paste"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                        if let sub = hoveredPurePasteHint ?? purePasteSubtitle, !sub.isEmpty {
                            Text(sub)
                                .font(.system(size: 10.5))
                                .foregroundStyle(hoveredPurePasteHint != nil ? mintAccent : secondaryInk)
                                .lineLimit(1)
                                .transition(.opacity)
                        }
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        menuIconAction(
                            systemImage: "wand.and.rays",
                            tint: mintAccent,
                            hint: L10n.t("立即清除剪贴板格式", "Clean clipboard now"),
                            isHighlighted: false,
                            onHoverChange: { hovered in
                                withAnimation(.easeOut(duration: 0.12)) {
                                    hoveredPurePasteHint = hovered ? L10n.t("立即清除剪贴板格式", "Clean clipboard now") : nil
                                }
                            },
                            action: { state.purifyClipboardNow() }
                        )

                        if state.purePasteConfig.isEnabled {
                            menuIconAction(
                                systemImage: "forward.frame",
                                tint: amberAccent,
                                hint: state.purePasteSkipNextArmed
                                    ? L10n.t("下一次复制将保留原格式", "Next copy keeps formatting")
                                    : L10n.t("跳过下一次复制", "Skip next copy"),
                                isHighlighted: state.purePasteSkipNextArmed,
                                onHoverChange: { hovered in
                                    withAnimation(.easeOut(duration: 0.12)) {
                                        hoveredPurePasteHint = hovered
                                            ? (state.purePasteSkipNextArmed
                                               ? L10n.t("已就绪：下次保留原格式", "Armed: keeping next copy")
                                               : L10n.t("下一次复制保留原格式", "Keep formatting next copy"))
                                            : nil
                                    }
                                },
                                action: { state.armSkipNextPurePasteCopy() }
                            )
                        }

                        menuGearButton(helpText: L10n.t("纯净粘贴规则", "Pure Paste Rules"), action: onOpenPurePaste)
                            .onHover { hovered in
                                withAnimation(.easeOut(duration: 0.12)) {
                                    hoveredPurePasteHint = hovered ? L10n.t("打开纯净粘贴规则", "Open Pure Paste rules") : nil
                                }
                            }
                    }

                    Toggle("", isOn: $state.purePasteConfig.isEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8.5)

                Rectangle()
                    .fill(subtleSeparator)
                    .frame(height: 0.75)
                    .padding(.horizontal, 11)

                guardToggleRow(
                    icon: "trash.slash.fill",
                    iconTint: violetAccent,
                    title: L10n.t("废纸篓监控", "Trash Monitor"),
                    subtitle: nil,
                    isOn: $state.isTrashMonitorEnabled
                )
            }
            .neatLiquidGlass(
                in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                tint: glassCardTint
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(glassBorder, lineWidth: 0.75)
            )

            // MARK: Minimal Action Buttons
            HStack(spacing: 8) {
                Button(action: onSmartScan) {
                    HStack(spacing: 5) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(skyAccent)
                        Text(L10n.t("体检", "Scan"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 29)
                    .neatLiquidGlass(
                        in: Capsule(),
                        tint: skyAccent.opacity(colorScheme == .dark ? 0.16 : 0.12),
                        interactive: true
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(skyAccent.opacity(colorScheme == .dark ? 0.35 : 0.28), lineWidth: 0.7)
                    )
                }
                .buttonStyle(MenuTactileButtonStyle(hoverScale: 1.03))

                Button(action: onOpenMain) {
                    HStack(spacing: 5) {
                        Image(systemName: "macwindow")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(secondaryInk)
                        Text(L10n.t("主界面", "Open"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.9))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 29)
                    .neatLiquidGlass(
                        in: Capsule(),
                        tint: glassCardTint,
                        interactive: true
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(glassBorder, lineWidth: 0.7)
                    )
                }
                .buttonStyle(MenuTactileButtonStyle(hoverScale: 1.03))
            }
        }
        .padding(13)
        .frame(width: 308)
        .background { popoverTintOverlay }
        .onAppear {
            state.refreshSystemMetrics()
        }
    }

    private var keepAwakeSubtitle: String? {
        guard state.keepAwakeState.isActive else { return nil }
        if let appName = state.keepAwakeState.activeTriggerAppName, state.keepAwakeState.expiresAt == nil {
            return appName
        }
        if let expires = state.keepAwakeState.expiresAt {
            return L10n.t("至 \(AppState.formatClockTime(expires))", "Until \(AppState.formatClockTime(expires))")
        }
        return state.keepAwakeConfig.allowDisplaySleep
            ? L10n.t("允许黑屏", "Display sleep OK")
            : L10n.t("一直开启", "Indefinitely")
    }

    private var purePasteSubtitle: String? {
        guard state.purePasteConfig.isEnabled else { return nil }
        if let until = state.purePastePausedUntil, until > Date() {
            return L10n.t("已暂停", "Paused")
        }
        if state.purePasteCleanedCount > 0 {
            return L10n.t("已处理 \(state.purePasteCleanedCount) 次", "\(state.purePasteCleanedCount) cleaned")
        }
        return nil
    }

    private func memoryMetricColumn(fraction: Double) -> some View {
        let clamped = min(max(fraction, 0), 1)
        let pct = Int((clamped * 100).rounded())
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "memorychip")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(violetAccent)
                Text(L10n.t("内存", "RAM"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(secondaryInk)
                Text("\(pct)%")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                Spacer(minLength: 2)
                Button {
                    state.reclaimMemoryNow()
                } label: {
                    Group {
                        if state.isReclaimingMemory {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.68)
                        } else {
                            BroomGlyph()
                                .stroke(violetAccent, style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))
                                .frame(width: 11.5, height: 11.5)
                                .rotationEffect(.degrees(isBroomHovered ? -14 : 0))
                        }
                    }
                    .frame(width: 21, height: 21)
                    .background(
                        Circle()
                            .fill(violetAccent.opacity(isBroomHovered ? 0.26 : (colorScheme == .dark ? 0.18 : 0.13)))
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(violetAccent.opacity(isBroomHovered ? 0.50 : 0.32), lineWidth: 0.6)
                    )
                }
                .buttonStyle(MenuTactileButtonStyle(hoverScale: 1.10))
                .onHover { hovered in
                    withAnimation(NeatTheme.snappySpring) { isBroomHovered = hovered }
                }
                .disabled(state.isReclaimingMemory)
                .help(L10n.t("释放闲置内存", "Free inactive memory"))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07))
                    Capsule()
                        .fill(violetAccent.opacity(0.88))
                        .frame(width: max(4, geo.size.width * clamped))
                }
            }
            .frame(height: 3)
        }
    }

    private func compactMetricColumn(icon: String, title: String, fraction: Double, tint: Color) -> some View {
        let clamped = min(max(fraction, 0), 1)
        let pct = Int((clamped * 100).rounded())
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(secondaryInk)
                Spacer()
                Text("\(pct)%")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07))
                    Capsule()
                        .fill(tint.opacity(0.88))
                        .frame(width: max(4, geo.size.width * clamped))
                }
            }
            .frame(height: 3)
        }
    }

    private func guardToggleRow(
        icon: String,
        iconTint: Color,
        title: String,
        subtitle: String?,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isOn.wrappedValue
                          ? iconTint.opacity(colorScheme == .dark ? 0.18 : 0.14)
                          : (colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.045)))
                    .frame(width: 26, height: 26)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isOn.wrappedValue ? iconTint : .secondary)
            }

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8.5)
    }

    private func menuIconAction(
        systemImage: String,
        tint: Color,
        hint: String,
        isHighlighted: Bool,
        onHoverChange: @escaping (Bool) -> Void,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isHighlighted ? .white : tint)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(isHighlighted
                              ? tint
                              : tint.opacity(colorScheme == .dark ? 0.16 : 0.12))
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isHighlighted ? Color.white.opacity(0.28) : tint.opacity(0.26),
                            lineWidth: 0.6
                        )
                )
        }
        .buttonStyle(MenuTactileButtonStyle(hoverScale: 1.09))
        .help(hint)
        .onHover(perform: onHoverChange)
    }

    private func menuGearButton(helpText: String, action: @escaping () -> Void) -> some View {
        MenuGearIconButton(
            secondaryInk: secondaryInk,
            helpText: helpText,
            action: action
        )
    }
}

private struct MenuGearIconButton: View {
    let secondaryInk: Color
    let helpText: String
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isHovered ? .primary : secondaryInk)
                .rotationEffect(.degrees(isHovered ? 32 : 0))
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(colorScheme == .dark
                              ? Color.white.opacity(isHovered ? 0.13 : 0.07)
                              : Color.black.opacity(isHovered ? 0.09 : 0.05))
                )
        }
        .buttonStyle(MenuTactileButtonStyle(hoverScale: 1.09))
        .onHover { hovered in
            withAnimation(NeatTheme.snappySpring) { isHovered = hovered }
        }
        .help(helpText)
    }
}

/// Subtle elastic hover-scale and tactile press feedback for menu bar controls.
private struct MenuTactileButtonStyle: ButtonStyle {
    var hoverScale: CGFloat = 1.07
    var pressScale: CGFloat = 0.94
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressScale : (isHovered ? hoverScale : 1.0))
            .animation(.spring(response: 0.24, dampingFraction: 0.68), value: isHovered)
            .animation(.spring(response: 0.18, dampingFraction: 0.72), value: configuration.isPressed)
            .onHover { hovered in
                isHovered = hovered
            }
    }
}

/// Minimalist broom vector glyph compatible with macOS 14+.
private struct BroomGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        // Handle (diagonal from top-right to middle)
        path.move(to: CGPoint(x: w * 0.88, y: h * 0.12))
        path.addLine(to: CGPoint(x: w * 0.48, y: h * 0.52))
        // Collar
        path.move(to: CGPoint(x: w * 0.36, y: h * 0.44))
        path.addLine(to: CGPoint(x: w * 0.56, y: h * 0.64))
        // Bristles fan
        path.move(to: CGPoint(x: w * 0.39, y: h * 0.47))
        path.addLine(to: CGPoint(x: w * 0.10, y: h * 0.68))
        path.addLine(to: CGPoint(x: w * 0.32, y: h * 0.90))
        path.addLine(to: CGPoint(x: w * 0.53, y: h * 0.61))
        return path
    }
}
