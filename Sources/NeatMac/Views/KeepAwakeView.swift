import NeatMacCore
import SwiftUI

struct KeepAwakeView: View {
    @Bindable var state: AppState
    @State private var customMinutes: Double = 60
    @State private var showCustomSlider = false
    @State private var newTriggerBundleID = ""
    @State private var newTriggerName = ""
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    private var accent: Color {
        appearance.resolvedAccent(for: .keepAwake)
    }

    private let gradient = NeatTheme.gradient(for: .keepAwake)

    var body: some View {
        VStack(spacing: 0) {
            headerView

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    durationCard
                    sleepBehaviorCard
                    automationCard
                    triggerAppsCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .onAppear {
            if state.keepAwakeConfig.defaultDurationMinutes > 0 {
                customMinutes = Double(state.keepAwakeConfig.defaultDurationMinutes)
            }
            if state.installedApps.isEmpty && !state.isLoadingApps {
                Task { await state.loadInstalledApps() }
            }
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(gradient)
                    .frame(width: 42, height: 42)
                    .shadow(color: accent.opacity(0.32), radius: 8, y: 3)
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("保持唤醒", "Keep Awake"))
                    .font(.title2.bold())
                Text(L10n.t("防止 Mac 进入睡眠、调暗屏幕或启动屏保，适合下载、演示、导出视频与长时间任务。", "Prevent Mac from sleeping, dimming the display, or starting the screensaver."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 8) {
                Text(state.keepAwakeState.isActive ? L10n.t("已开启", "Active") : L10n.t("已关闭", "Off"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(state.keepAwakeState.isActive ? accent : .secondary)
                Toggle("", isOn: Binding(
                    get: { state.keepAwakeState.isActive },
                    set: { state.toggleKeepAwake($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .neatCard(cornerRadius: 10, isHighlighted: state.keepAwakeState.isActive, accent: accent)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    // MARK: - Duration Card

    private var durationCard: some View {
        let power = state.keepAwakeState.powerStatus

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(state.keepAwakeState.isActive ? NeatTheme.brandEmerald : Color.secondary.opacity(0.4))
                            .frame(width: 8, height: 8)
                        Text(activeStatusHeadline)
                            .font(.headline)
                    }
                    if let reason = state.keepAwakeState.lastReason, !reason.isEmpty {
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                // Power source badge
                HStack(spacing: 6) {
                    Image(systemName: power.isOnACPower ? "bolt.fill" : "battery.75")
                        .font(.caption)
                        .foregroundStyle(power.isOnACPower ? NeatTheme.brandEmerald : accent)
                    if power.hasBattery, let pct = power.batteryPercentage {
                        Text(power.isOnACPower
                             ? L10n.t("已接电源 · \(pct)%", "AC Power · \(pct)%")
                             : L10n.t("使用电池 · \(pct)%", "Battery · \(pct)%"))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L10n.t("外接电源", "AC Power"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.05), in: Capsule())
            }

            // Preset Duration Buttons
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L10n.t("持续时间", "Duration"))
                        .font(.subheadline.weight(.medium))
                    if state.keepAwakeConfig.defaultDurationMinutes > 0 {
                        Text("(\(formatMinutes(state.keepAwakeConfig.defaultDurationMinutes)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        withAnimation(NeatTheme.snappySpring) {
                            showCustomSlider.toggle()
                        }
                    } label: {
                        Label(
                            L10n.t("自定义时长", "Custom"),
                            systemImage: "slider.horizontal.3"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(showCustomSlider ? accent : .secondary)
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 8) {
                    ForEach(KeepAwakeDurationPreset.quickPresets) { preset in
                        let minutes: Int = {
                            switch preset {
                            case .indefinite: return 0
                            case .minutes(let m): return m
                            }
                        }()
                        let isSelected = state.keepAwakeConfig.defaultDurationMinutes == minutes
                        Button {
                            if minutes > 0 {
                                customMinutes = Double(minutes)
                            }
                            state.activateKeepAwake(durationMinutes: minutes)
                        } label: {
                            VStack(spacing: 2) {
                                Text(preset.shortLabel)
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded).monospacedDigit())
                                Text(preset.localizedTitle)
                                    .font(.system(size: 10))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .foregroundStyle(isSelected ? .white : .primary)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? AnyShapeStyle(gradient)
                                            : AnyShapeStyle(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? Color.white.opacity(0.25) : Color.primary.opacity(0.07),
                                        lineWidth: 0.8
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if showCustomSlider {
                    HStack(spacing: 12) {
                        Slider(value: $customMinutes, in: 5...720, step: 5)
                            .tint(accent)
                        Text(formatMinutes(Int(customMinutes)))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .frame(width: 96, alignment: .trailing)
                        Button(L10n.t("应用并开启", "Start")) {
                            state.activateKeepAwake(durationMinutes: Int(customMinutes))
                        }
                        .buttonStyle(NeatPrimaryButtonStyle(gradient: gradient))
                    }
                    .padding(.top, 4)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .padding(16)
        .neatCard(cornerRadius: 14, isHighlighted: state.keepAwakeState.isActive, accent: accent)
    }

    // MARK: - Sleep Behavior

    private var sleepBehaviorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: L10n.t("休眠方式", "Sleep Behavior"),
                subtitle: L10n.t("控制屏幕与合盖时的电源策略。", "Control display sleep and lid-closed behavior.")
            )

            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $state.keepAwakeConfig.allowDisplaySleep) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("允许屏幕休眠", "Allow Display Sleep"))
                            .font(.subheadline.weight(.medium))
                        Text(L10n.t("允许屏幕保护程序启动并关闭显示器，同时防止系统进入睡眠。", "Allow screensaver and display sleep while keeping the system awake."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Divider().opacity(0.4)

                Toggle(isOn: $state.keepAwakeConfig.keepAwakeWhenLidClosed) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("合盖时保持唤醒", "Keep Awake When Lid Closed"))
                            .font(.subheadline.weight(.medium))
                        Text(L10n.t("合上 MacBook 屏幕时继续保持系统运行，建议在连接电源时使用。", "Keep the system running with the lid closed. Recommended on AC power."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }
            .padding(14)
            .neatCard(cornerRadius: 14)
        }
    }

    // MARK: - Power & Startup Automation

    private var automationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: L10n.t("自动切换与电池保护", "Automation & Battery Guard"),
                subtitle: L10n.t("随启动、唤醒或电源插拔自动开启与停止。", "Automatically toggle based on launch, wake, and power changes.")
            )

            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $state.keepAwakeConfig.activateOnLaunch) {
                    Text(L10n.t("启动 NeatMac 时自动开启", "Activate when NeatMac launches"))
                        .font(.subheadline.weight(.medium))
                }
                .toggleStyle(.switch)

                Divider().opacity(0.35)

                Toggle(isOn: $state.keepAwakeConfig.activateAfterWake) {
                    Text(L10n.t("Mac 唤醒后自动重新开启", "Re-activate after Mac wakes"))
                        .font(.subheadline.weight(.medium))
                }
                .toggleStyle(.switch)

                Divider().opacity(0.35)

                Toggle(isOn: $state.keepAwakeConfig.activateOnChargerConnect) {
                    Text(L10n.t("连接充电器时开启", "Activate when charger is connected"))
                        .font(.subheadline.weight(.medium))
                }
                .toggleStyle(.switch)

                Divider().opacity(0.35)

                Toggle(isOn: $state.keepAwakeConfig.deactivateOnChargerDisconnect) {
                    Text(L10n.t("断开充电器时停止", "Deactivate when charger is disconnected"))
                        .font(.subheadline.weight(.medium))
                }
                .toggleStyle(.switch)

                Divider().opacity(0.35)

                HStack(spacing: 12) {
                    Toggle(isOn: $state.keepAwakeConfig.deactivateOnLowBattery) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("低电量自动停止", "Deactivate on Low Battery"))
                                .font(.subheadline.weight(.medium))
                            Text(L10n.t("使用电池且电量低于设定值时自动停止，避免耗尽电量。", "Stop automatically on battery power when level drops below threshold."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Spacer()

                    if state.keepAwakeConfig.deactivateOnLowBattery {
                        Picker("", selection: $state.keepAwakeConfig.lowBatteryThreshold) {
                            Text("10%").tag(10)
                            Text("15%").tag(15)
                            Text("20%").tag(20)
                            Text("30%").tag(30)
                        }
                        .labelsHidden()
                        .frame(width: 82)
                    }
                }
            }
            .padding(14)
            .neatCard(cornerRadius: 14)
        }
    }

    // MARK: - Trigger Apps

    private var triggerAppsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: L10n.t("按应用自动唤醒", "Keep Awake for Specific Apps"),
                subtitle: L10n.t("以下任意应用正在运行时自动保持唤醒，退出后自动恢复休眠。", "Automatically stay awake while any listed app is running.")
            )

            HStack(spacing: 10) {
                if !state.installedApps.isEmpty {
                    Menu {
                        ForEach(state.installedApps.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })) { app in
                            Button {
                                state.addKeepAwakeTriggerApp(bundleID: app.bundleIdentifier, displayName: app.name)
                            } label: {
                                Text("\(app.name) (\(app.bundleIdentifier))")
                            }
                        }
                    } label: {
                        Label(L10n.t("选择应用…", "Choose App…"), systemImage: "plus.app")
                    }
                    .menuStyle(.borderlessButton)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(appearance.theme.inputFillColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1)
                    )
                }

                TextField(L10n.t("或输入 Bundle ID，例如 com.apple.FinalCut", "Bundle ID, e.g. com.apple.FinalCut"), text: $newTriggerBundleID)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(appearance.theme.inputFillColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1)
                    )

                TextField(L10n.t("名称（可选）", "Name (optional)"), text: $newTriggerName)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .padding(.horizontal, 10)
                    .frame(width: 140, height: 32)
                    .background(appearance.theme.inputFillColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1)
                    )

                Button(L10n.t("添加", "Add")) {
                    withAnimation(NeatTheme.snappySpring) {
                        state.addKeepAwakeTriggerApp(bundleID: newTriggerBundleID, displayName: newTriggerName)
                        newTriggerBundleID = ""
                        newTriggerName = ""
                    }
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: gradient))
                .disabled(newTriggerBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(14)
            .neatCard(cornerRadius: 14)

            if state.keepAwakeConfig.triggerApps.isEmpty {
                Text(L10n.t("未添加应用。可添加视频剪辑、下载或编译工具，运行时自动防休眠。", "No trigger apps added yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 8) {
                    ForEach(state.keepAwakeConfig.triggerApps) { app in
                        let isMatched = state.keepAwakeState.activeTriggerAppName == app.displayName
                        HStack(spacing: 10) {
                            Image(systemName: "app.badge.checkmark")
                                .foregroundStyle(isMatched ? NeatTheme.brandEmerald : accent)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(app.displayName)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    if isMatched {
                                        NeatBadgePill(text: L10n.t("运行中", "Running"), color: NeatTheme.brandEmerald)
                                    }
                                }
                                Text(app.bundleIdentifier)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            NeatIconActionButton(
                                systemImage: "xmark.circle.fill",
                                helpText: L10n.t("移除应用", "Remove App"),
                                tint: .secondary
                            ) {
                                withAnimation(NeatTheme.snappySpring) {
                                    state.removeKeepAwakeTriggerApp(bundleID: app.bundleIdentifier)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .neatCard(cornerRadius: 10, isHighlighted: isMatched, accent: NeatTheme.brandEmerald)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private var activeStatusHeadline: String {
        if !state.keepAwakeState.isActive {
            return L10n.t("当前未开启", "Inactive")
        }
        if let appName = state.keepAwakeState.activeTriggerAppName, state.keepAwakeState.expiresAt == nil {
            return L10n.t("因 \(appName) 运行保持唤醒", "Awake while \(appName) is running")
        }
        if let expires = state.keepAwakeState.expiresAt {
            return L10n.t("保持唤醒至 \(AppState.formatClockTime(expires))", "Active until \(AppState.formatClockTime(expires))")
        }
        return L10n.t("保持唤醒中（一直开启）", "Active indefinitely")
    }

    private func formatMinutes(_ total: Int) -> String {
        if total <= 0 { return L10n.t("一直开启", "Indefinitely") }
        let h = total / 60
        let m = total % 60
        if h > 0 && m > 0 {
            return L10n.t("\(h) 小时 \(m) 分钟", "\(h) hr \(m) min")
        } else if h > 0 {
            return L10n.t("\(h) 小时", "\(h) hr")
        }
        return L10n.t("\(m) 分钟", "\(m) min")
    }

    private func sectionHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
