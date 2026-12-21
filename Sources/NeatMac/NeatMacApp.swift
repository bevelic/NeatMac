import AppKit
import NeatMacCore
import SwiftUI

final class NeatMacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in menu bar when trash monitor is enabled
        let key = "NeatMac.isTrashMonitorEnabled"
        if UserDefaults.standard.object(forKey: key) == nil {
            return false
        }
        return !UserDefaults.standard.bool(forKey: key)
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

        MenuBarExtra("NeatMac", systemImage: appState.isTrashMonitorEnabled ? "sparkles" : "sparkle") {
            MenuBarWidgetView(
                state: appState,
                onOpenMain: {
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
    let onSmartScan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(NeatTheme.brandGradient)
                        .frame(width: 28, height: 28)
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("NeatMac")
                        .font(.subheadline.weight(.bold))
                    Text(state.isTrashMonitorEnabled
                         ? L10n.t("废纸篓监控运行中", "Trash Monitor Active")
                         : L10n.t("废纸篓监控已暂停", "Trash Monitor Paused"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    state.refreshSystemMetrics()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            if let m = state.systemMetrics {
                VStack(spacing: 8) {
                    // Disk
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Label(L10n.t("磁盘可用", "Disk Free"), systemImage: "internaldrive.fill")
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text("\(ByteFormat.string(from: m.disk.availableBytes)) / \(ByteFormat.string(from: m.disk.totalBytes))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: m.disk.usedFraction)
                            .tint(m.disk.usedFraction > 0.85 ? NeatTheme.brandCoral : NeatTheme.brandBlue)
                    }

                    // Memory & CPU
                    HStack(spacing: 10) {
                        HStack(spacing: 5) {
                            Image(systemName: "memorychip")
                                .foregroundStyle(NeatTheme.brandViolet)
                            Text(L10n.t("内存", "RAM"))
                            Spacer()
                            Text("\(Int((m.memory.usedFraction * 100).rounded()))%")
                                .fontWeight(.semibold)
                                .monospacedDigit()
                        }
                        .font(.caption)
                        .padding(8)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                        HStack(spacing: 5) {
                            Image(systemName: "cpu")
                                .foregroundStyle(NeatTheme.brandEmerald)
                            Text("CPU")
                            Spacer()
                            Text("\(Int((m.cpuUsageFraction * 100).rounded()))%")
                                .fontWeight(.semibold)
                                .monospacedDigit()
                        }
                        .font(.caption)
                        .padding(8)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            Toggle(L10n.t("应用废纸篓监控", "App Trash Monitor"), isOn: $state.isTrashMonitorEnabled)
                .toggleStyle(.switch)
                .font(.caption)

            Divider()

            HStack(spacing: 8) {
                Button(action: onSmartScan) {
                    Label(L10n.t("一键体检", "Smart Scan"), systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.brandGradient))

                Button(action: onOpenMain) {
                    Label(L10n.t("打开主界面", "Open App"), systemImage: "macwindow")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NeatSecondaryButtonStyle())
            }

            HStack {
                if state.totalCumulativeFreedBytes > 0 {
                    Text(L10n.t("累计已释放 \(ByteFormat.string(from: state.totalCumulativeFreedBytes))", "Reclaimed \(ByteFormat.string(from: state.totalCumulativeFreedBytes))"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("退出 NeatMac", "Quit NeatMac")) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear {
            state.refreshSystemMetrics()
        }
    }
}
