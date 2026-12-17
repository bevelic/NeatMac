import AppKit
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
                .frame(minWidth: 1000, minHeight: 650)
        }
        .defaultSize(width: 1160, height: 740)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra("NeatMac", systemImage: appState.isTrashMonitorEnabled ? "sparkles" : "sparkle") {
            HStack {
                Text(appState.isTrashMonitorEnabled ? "废纸篓监控：运行中" : "废纸篓监控：已暂停")
            }
            .disabled(true)

            Divider()

            Button("打开 NeatMac 主窗口") {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }

            Toggle("应用废纸篓监控", isOn: $appState.isTrashMonitorEnabled)

            Button(appState.availableUpdate.map { "发现新版本 v\($0.version)…" } ?? "检查更新…") {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
                if appState.availableUpdate != nil {
                    appState.showUpdateSheet = true
                } else {
                    Task { await appState.checkForUpdates(manual: true) }
                }
            }

            Divider()

            Button("退出 NeatMac") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
