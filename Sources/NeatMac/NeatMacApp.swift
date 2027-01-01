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

    // Modern muted palette: crisp legibility without harsh neon glare
    private let skyAccent = Color(red: 0.34, green: 0.58, blue: 0.96)
    private let mintAccent = Color(red: 0.22, green: 0.74, blue: 0.68)
    private let amberAccent = Color(red: 0.90, green: 0.62, blue: 0.28)
    private let violetAccent = Color(red: 0.58, green: 0.54, blue: 0.92)
    private let emeraldAccent = Color(red: 0.26, green: 0.78, blue: 0.56)

    private var activeGuardCount: Int {
        (state.isTrashMonitorEnabled ? 1 : 0)
            + (state.purePasteConfig.isEnabled ? 1 : 0)
            + (state.keepAwakeState.isActive ? 1 : 0)
    }

    private var headerSubtitle: String {
        var active: [String] = []
        if state.keepAwakeState.isActive { active.append(L10n.t("保持唤醒", "Keep Awake")) }
        if state.purePasteConfig.isEnabled { active.append(L10n.t("纯净粘贴", "Pure Paste")) }
        if state.isTrashMonitorEnabled { active.append(L10n.t("废纸篓监控", "Trash Monitor")) }
        if active.isEmpty {
            return L10n.t("后台功能均已关闭", "All background tools off")
        }
        return active.joined(separator: " · ")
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
            // MARK: Header
            HStack(spacing: 10) {
                Image(nsImage: AppIconManager.previewImage(for: state.appIconPreset))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 30, height: 30)
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.10), radius: 4, y: 1.5)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text("NeatMac")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                        if activeGuardCount > 0 {
                            Circle()
                                .fill(emeraldAccent)
                                .frame(width: 5.5, height: 5.5)
                        }
                    }
                    Text(headerSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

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
                        .rotationEffect(.degrees(isRefreshing ? 360 : 0))
                        .frame(width: 26, height: 26)
                        .neatLiquidGlass(in: Circle(), tint: glassCardTint, interactive: true)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary.opacity(0.82))
                .help(L10n.t("刷新系统状态", "Refresh metrics"))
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
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 0)

                    menuChevronLink(title: L10n.t("设置", "Options"), action: onOpenKeepAwake)
                }
                .padding(.horizontal, 11)
                .padding(.bottom, 9)
                .padding(.top, 1)

                Rectangle()
                    .fill(subtleSeparator)
                    .frame(height: 0.75)
                    .padding(.horizontal, 11)

                guardToggleRow(
                    icon: "doc.plaintext.fill",
                    iconTint: mintAccent,
                    title: L10n.t("纯净粘贴", "Pure Paste"),
                    subtitle: purePasteSubtitle,
                    isOn: $state.purePasteConfig.isEnabled
                )

                HStack(spacing: 6) {
                    menuQuickPill(
                        title: L10n.t("去格式", "Clean"),
                        icon: "wand.and.rays",
                        tint: mintAccent
                    ) {
                        state.purifyClipboardNow()
                    }

                    if state.purePasteConfig.isEnabled {
                        menuQuickPill(
                            title: state.purePasteSkipNextArmed
                                ? L10n.t("将跳过下次", "Skipping")
                                : L10n.t("跳过下次", "Skip Next"),
                            icon: "forward.frame",
                            tint: amberAccent,
                            isHighlighted: state.purePasteSkipNextArmed
                        ) {
                            state.armSkipNextPurePasteCopy()
                        }
                    }

                    Spacer(minLength: 0)

                    menuChevronLink(title: L10n.t("规则", "Rules"), action: onOpenPurePaste)
                }
                .padding(.horizontal, 11)
                .padding(.bottom, 9)
                .padding(.top, 1)

                Rectangle()
                    .fill(subtleSeparator)
                    .frame(height: 0.75)
                    .padding(.horizontal, 11)

                guardToggleRow(
                    icon: "trash.slash.fill",
                    iconTint: violetAccent,
                    title: L10n.t("应用废纸篓监控", "App Trash Monitor"),
                    subtitle: state.isTrashMonitorEnabled
                        ? L10n.t("卸载应用时提醒清理残留", "Alerts on trashed app leftovers")
                        : L10n.t("已关闭", "Off"),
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

            // MARK: Action Buttons
            HStack(spacing: 8) {
                Button(action: onSmartScan) {
                    Label(L10n.t("一键体检", "Smart Scan"), systemImage: "wand.and.stars")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 33)
                        .background(
                            LinearGradient(
                                colors: [skyAccent, Color(red: 0.22, green: 0.66, blue: 0.88)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.30), lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)

                Button(action: onOpenMain) {
                    Label(L10n.t("打开主界面", "Open App"), systemImage: "macwindow")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 33)
                        .neatLiquidGlass(
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous),
                            tint: glassCardTint,
                            interactive: true
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(glassBorder, lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
            }

            // MARK: Footer
            HStack {
                if state.totalCumulativeFreedBytes > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(mintAccent)
                        Text(L10n.t("累计释放 \(ByteFormat.string(from: state.totalCumulativeFreedBytes))", "Reclaimed \(ByteFormat.string(from: state.totalCumulativeFreedBytes))"))
                            .font(.system(size: 10.5, design: .rounded).monospacedDigit())
                            .foregroundStyle(secondaryInk)
                    }
                }
                Spacer()
                Button(L10n.t("退出 NeatMac", "Quit NeatMac")) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(secondaryInk)
            }
            .padding(.horizontal, 3)
            .padding(.top, 1)
        }
        .padding(14)
        .frame(width: 316)
        .background { popoverTintOverlay }
        .onAppear {
            state.refreshSystemMetrics()
        }
    }

    private var keepAwakeSubtitle: String {
        if !state.keepAwakeState.isActive {
            return L10n.t("已关闭", "Off")
        }
        if let appName = state.keepAwakeState.activeTriggerAppName, state.keepAwakeState.expiresAt == nil {
            return L10n.t("因 \(appName) 运行保持唤醒", "Active for \(appName)")
        }
        if let expires = state.keepAwakeState.expiresAt {
            let suffix = state.keepAwakeConfig.allowDisplaySleep ? L10n.t(" · 允许黑屏", " · Display sleep OK") : ""
            return L10n.t("保持至 \(AppState.formatClockTime(expires))\(suffix)", "Until \(AppState.formatClockTime(expires))\(suffix)")
        }
        return state.keepAwakeConfig.allowDisplaySleep
            ? L10n.t("一直开启 · 允许屏幕休眠", "Indefinitely · Display sleep OK")
            : L10n.t("一直开启 · 屏幕常亮", "Indefinitely · Screen awake")
    }

    private var purePasteSubtitle: String {
        if !state.purePasteConfig.isEnabled {
            return L10n.t("已关闭", "Off")
        }
        if let until = state.purePastePausedUntil, until > Date() {
            return L10n.t("已暂停", "Paused")
        }
        if state.purePasteCleanedCount > 0 {
            return L10n.t("运行中 · 已处理 \(state.purePasteCleanedCount) 次", "Active · \(state.purePasteCleanedCount) cleaned")
        }
        return L10n.t("复制时自动清除格式", "Strips formatting on copy")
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
                    HStack(spacing: 3) {
                        if state.isReclaimingMemory {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.75)
                        } else {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        Text(state.isReclaimingMemory ? L10n.t("清理中", "Cleaning") : L10n.t("释放", "Free"))
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(violetAccent)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule()
                            .fill(violetAccent.opacity(colorScheme == .dark ? 0.18 : 0.13))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(violetAccent.opacity(0.32), lineWidth: 0.6)
                    )
                }
                .buttonStyle(.plain)
                .disabled(state.isReclaimingMemory)
                .help(L10n.t("一键释放闲置内存", "Free inactive memory"))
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
        subtitle: String,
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
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
    }

    private func menuQuickPill(
        title: String,
        icon: String,
        tint: Color,
        isHighlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(isHighlighted ? .white : .primary.opacity(0.92))
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(isHighlighted
                          ? tint
                          : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isHighlighted ? Color.white.opacity(0.28) : Color.white.opacity(colorScheme == .dark ? 0.14 : 0.45),
                        lineWidth: 0.65
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func menuChevronLink(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(title)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(secondaryInk)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
