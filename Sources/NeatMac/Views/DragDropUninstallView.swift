import AppKit
import NeatMacCore
import SwiftUI
import UniformTypeIdentifiers

struct DragDropUninstallView: View {
    @Bindable var state: AppState
    @State private var isTargeted = false
    @State private var breathe = false

    var body: some View {
        VStack(spacing: 0) {
            if state.isScanningDroppedApp {
                ScanningRadarView(
                    title: "正在解析应用程序",
                    subtitle: "正在读取 Bundle ID 并扫描全部用户与系统关联文件…",
                    accent: NeatTheme.brandCyan,
                    symbol: "arrow.down.app.fill"
                )
            } else if let report = state.droppedAppReport {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(NeatTheme.gradient(for: .dragDrop))
                            .frame(width: 28, height: 28)
                        Image(systemName: "arrow.down.app.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    Text("拖拽卸载预览")
                        .font(.headline)
                    Spacer()
                    Button("拖入其他应用") {
                        withAnimation(NeatTheme.snappySpring) {
                            state.droppedAppReport = nil
                            state.droppedAppFileIDs = []
                            state.dropErrorMessage = nil
                        }
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)

                Divider().opacity(0.5)

                AppReportDetailView(
                    report: report,
                    selectedIDs: $state.droppedAppFileIDs,
                    deletionMode: $state.deletionMode,
                    isQuitting: state.isQuittingApp,
                    isDeleting: state.isDeleting,
                    onQuit: { force in
                        Task { _ = await state.quitApp(report.app, force: force, isDroppedTarget: true) }
                    },
                    onExclude: { item in
                        state.addExclusion(kind: .path, value: item.url.path, note: "拖拽卸载排除")
                    },
                    onUninstall: {
                        state.requestUninstallDroppedApp()
                    },
                    onQuitAndUninstall: {
                        Task {
                            let stopped = await state.quitApp(report.app, force: false, isDroppedTarget: true)
                            if stopped {
                                state.requestUninstallDroppedApp()
                            }
                        }
                    }
                )
            } else {
                dropZoneView
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private var dropZoneView: some View {
        VStack(spacing: 20) {
            Spacer()

            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(NeatTheme.brandCyan.opacity(isTargeted ? 0.24 : 0.12))
                        .frame(width: 112, height: 112)
                        .scaleEffect(isTargeted ? 1.15 : (breathe ? 1.05 : 0.96))
                        .animation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true), value: breathe)

                    Circle()
                        .fill(NeatTheme.gradient(for: .dragDrop))
                        .frame(width: 76, height: 76)
                        .shadow(color: NeatTheme.brandCyan.opacity(0.4), radius: isTargeted ? 18 : 10, y: 5)

                    Image(systemName: isTargeted ? "arrow.down.app.fill" : "arrow.down.app")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.white)
                        .offset(y: isTargeted ? 3 : 0)
                }
                .animation(NeatTheme.bouncySpring, value: isTargeted)

                VStack(spacing: 6) {
                    Text(isTargeted ? "松开立即扫描该应用" : "将 .app 应用拖放到此处")
                        .font(.title2.bold())

                    Text("NeatMac 将立即解析 Bundle Identifier，深度扫描 ~/Library、厂商子目录、用户缓存与系统级路径，供你确认后干净卸载。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 440)
                }

                Button {
                    chooseAppFromPanel()
                } label: {
                    Label("从访达选择 .app 文件…", systemImage: "folder.badge.plus")
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .dragDrop)))
                .padding(.top, 4)

                if let error = state.dropErrorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(NeatTheme.brandAmber)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(NeatTheme.brandAmber.opacity(0.12), in: Capsule())
                }
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 44)
            .frame(maxWidth: 580)
            .neatCard(cornerRadius: 22, isHighlighted: isTargeted, accent: NeatTheme.brandCyan)
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(
                        isTargeted ? NeatTheme.brandCyan : NeatTheme.brandCyan.opacity(0.28),
                        style: StrokeStyle(lineWidth: isTargeted ? 2.5 : 1.5, dash: [9, 7])
                    )
            )
            .scaleEffect(isTargeted ? 1.02 : 1.0)
            .animation(NeatTheme.bouncySpring, value: isTargeted)

            Spacer()
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { breathe = true }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let validProviders = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !validProviders.isEmpty else { return false }

        for provider in validProviders {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    await state.handleDroppedURLs([url])
                }
            }
        }
        return true
    }

    private func chooseAppFromPanel() {
        let panel = NSOpenPanel()
        panel.title = "选择要卸载的应用程序"
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        if panel.runModal() == .OK, let url = panel.url {
            Task {
                await state.handleDroppedURLs([url])
            }
        }
    }
}
