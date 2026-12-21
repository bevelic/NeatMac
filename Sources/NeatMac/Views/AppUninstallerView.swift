import NeatMacCore
import SwiftUI

struct AppUninstallerView: View {
    @Bindable var state: AppState
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            appListPane
                .frame(width: 310)

            Rectangle()
                .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06))
                .frame(width: 1)

            appDetailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            if state.installedApps.isEmpty {
                await state.loadInstalledApps()
            }
        }
    }

    private var appListPane: some View {
        VStack(spacing: 0) {
            // Header + Search + Sort
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("已安装应用")
                        .font(.title3.bold())
                    Spacer()
                    if !state.installedApps.isEmpty {
                        Text("\(state.filteredInstalledApps.count) 个")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    NeatIconActionButton(
                        systemImage: "arrow.clockwise",
                        helpText: "重新扫描已安装应用",
                        tint: NeatTheme.brandIndigo
                    ) {
                        Task { await state.loadInstalledApps() }
                    }
                    .disabled(state.isLoadingApps)
                }

                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("搜索名称或 Bundle ID", text: $state.appSearchQuery)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                    if !state.appSearchQuery.isEmpty {
                        Button {
                            withAnimation(NeatTheme.snappySpring) {
                                state.appSearchQuery = ""
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.85))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )

                NeatDropdownButton(
                    title: state.appSortOrder.rawValue,
                    icon: "arrow.up.arrow.down",
                    iconTint: NeatTheme.brandIndigo,
                    compact: true,
                    expandToFill: true
                ) {
                    ForEach(AppSortOrder.allCases) { order in
                        Button {
                            withAnimation(NeatTheme.snappySpring) {
                                state.appSortOrder = order
                            }
                        } label: {
                            HStack {
                                Text(order.rawValue)
                                if state.appSortOrder == order {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider().opacity(0.5)

            if state.isLoadingApps && state.installedApps.isEmpty {
                ScanningRadarView(
                    title: "正在扫描应用",
                    subtitle: "正在检索 /Applications 与 ~/Applications…",
                    accent: NeatTheme.brandIndigo,
                    symbol: "square.stack.3d.up"
                )
            } else if state.filteredInstalledApps.isEmpty {
                NeatEmptyStateView(
                    icon: "app.dashed",
                    title: "未找到应用",
                    subtitle: state.appSearchQuery.isEmpty
                        ? "在应用程序目录中未检测到应用。"
                        : "没有匹配「\(state.appSearchQuery)」的应用。",
                    accent: NeatTheme.brandIndigo
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(state.filteredInstalledApps) { app in
                            AppListRow(
                                app: app,
                                isSelected: state.selectedAppID == app.id,
                                showInstallDate: state.appSortOrder == .installedNewest || state.appSortOrder == .installedOldest
                            ) {
                                Task { await state.selectApp(app) }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
            }
        }
        .background(colorScheme == .dark ? Color.black.opacity(0.14) : Color.white.opacity(0.35))
    }

    private var appDetailPane: some View {
        Group {
            if state.isScanningApp {
                ScanningRadarView(
                    title: "正在扫描关联文件",
                    subtitle: "正在检索 ~/Library、厂商子目录、用户缓存与系统级路径…",
                    accent: NeatTheme.brandIndigo,
                    symbol: "doc.text.magnifyingglass"
                )
            } else if let report = state.selectedAppReport {
                AppReportDetailView(
                    report: report,
                    selectedIDs: $state.selectedAppFileIDs,
                    deletionMode: $state.deletionMode,
                    isQuitting: state.isQuittingApp,
                    isDeleting: state.isDeleting,
                    onQuit: { force in
                        Task { _ = await state.quitApp(report.app, force: force, isDroppedTarget: false) }
                    },
                    onExclude: { item in
                        state.addExclusion(kind: .path, value: item.url.path, note: "来自 \(report.app.name)")
                    },
                    onUninstall: {
                        state.requestUninstallSelectedApp()
                    },
                    onQuitAndUninstall: {
                        Task {
                            let stopped = await state.quitApp(report.app, force: false, isDroppedTarget: false)
                            if stopped {
                                state.requestUninstallSelectedApp()
                            }
                        }
                    }
                )
            } else {
                NeatEmptyStateView(
                    icon: "square.stack.3d.up.slash",
                    title: "选择要卸载的应用",
                    subtitle: "在左侧列表中选择一个应用扫描关联文件，或直接将任意 .app 拖入窗口。",
                    accent: NeatTheme.brandIndigo
                )
            }
        }
    }
}

private struct AppListRow: View {
    let app: InstalledApp
    let isSelected: Bool
    var showInstallDate: Bool = false
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private static let installDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                FileIconView(url: app.url, size: 32)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(app.name)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if app.isRunning {
                            Circle()
                                .fill(NeatTheme.brandEmerald)
                                .frame(width: 7, height: 7)
                                .shadow(color: NeatTheme.brandEmerald.opacity(0.6), radius: 3)
                                .help("正在运行")
                        }
                        if app.isSystemApp {
                            Image(systemName: "lock.shield.fill")
                                .font(.caption2)
                                .foregroundStyle(NeatTheme.brandAmber)
                                .help("Apple 系统应用受保护")
                        }
                    }

                    Text(app.bundleIdentifier.isEmpty ? app.url.path : app.bundleIdentifier)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(ByteFormat.string(from: app.bundleSize))
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(isSelected ? NeatTheme.brandIndigo : .secondary)
                    if showInstallDate, let date = app.installedDate {
                        Text(Self.installDateFormatter.string(from: date))
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(colorScheme == .dark ? NeatTheme.brandIndigo.opacity(0.22) : Color.white)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(NeatTheme.brandIndigo.opacity(0.45), lineWidth: 1.2)
                        )
                        .shadow(color: NeatTheme.brandIndigo.opacity(0.10), radius: 6, y: 2)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.6))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}

struct AppReportDetailView: View {
    let report: AppScanReport
    @Binding var selectedIDs: Set<String>
    @Binding var deletionMode: DeletionMode
    let isQuitting: Bool
    let isDeleting: Bool
    let onQuit: (Bool) -> Void
    let onExclude: (ScannedFileItem) -> Void
    let onUninstall: () -> Void
    let onQuitAndUninstall: () -> Void

    private var selectedItems: [ScannedFileItem] {
        report.items.filter { selectedIDs.contains($0.id) }
    }

    private var selectedSize: Int64 {
        selectedItems.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 16) {
                    // Hero App Card
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 16) {
                            FileIconView(url: report.app.url, size: 58)
                                .shadow(color: Color.black.opacity(0.15), radius: 8, y: 4)

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text(report.app.name)
                                        .font(.title2.bold())
                                    NeatBadgePill(text: "v\(report.app.version)", color: NeatTheme.brandIndigo)
                                    if report.app.isRunning {
                                        NeatBadgePill(text: "运行中", color: NeatTheme.brandEmerald, icon: "circle.fill")
                                    }
                                }

                                if !report.app.bundleIdentifier.isEmpty {
                                    Text(report.app.bundleIdentifier)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }

                                Text(report.app.url.path)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 3) {
                                Text(ByteFormat.string(from: report.totalRemovableSize))
                                    .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(NeatTheme.brandGradient)
                                    .contentTransition(.numericText())
                                Text("共 \(report.items.count) 项关联文件")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if report.app.isRunning {
                            RunningAppBanner(app: report.app, isQuitting: isQuitting, onQuit: onQuit)
                        }

                        if report.app.isSystemApp {
                            HStack(spacing: 8) {
                                Image(systemName: "lock.shield.fill")
                                    .foregroundStyle(NeatTheme.brandAmber)
                                Text("这是受保护的 Apple 系统应用，NeatMac 不会自动卸载它。")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(NeatTheme.brandAmber.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(18)
                    .neatCard(cornerRadius: 16)

                    // Removable files card
                    if !report.removableItems.isEmpty {
                        VStack(spacing: 0) {
                            HStack {
                                Label("可清理项目（\(report.removableItems.count)）", systemImage: "checkmark.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(NeatTheme.brandIndigo)
                                Spacer()
                                Button("全选") {
                                    withAnimation(NeatTheme.snappySpring) {
                                        selectedIDs = Set(report.removableItems.map(\.id))
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(NeatTheme.brandIndigo)

                                Text("·").foregroundStyle(.quaternary)

                                Button("清空") {
                                    withAnimation(NeatTheme.snappySpring) {
                                        selectedIDs.removeAll()
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            Divider().opacity(0.45)

                            LazyVStack(spacing: 2) {
                                ForEach(report.removableItems) { item in
                                    ScannedFileRow(
                                        item: item,
                                        isSelected: selectedIDs.contains(item.id),
                                        onToggle: {
                                            withAnimation(NeatTheme.snappySpring) {
                                                if selectedIDs.contains(item.id) {
                                                    selectedIDs.remove(item.id)
                                                } else {
                                                    selectedIDs.insert(item.id)
                                                }
                                            }
                                        },
                                        onExclude: { onExclude(item) }
                                    )
                                }
                            }
                            .padding(8)
                        }
                        .neatCard(cornerRadius: 14)
                    }

                    // Manual / admin system items card
                    if !report.manualItems.isEmpty {
                        VStack(spacing: 0) {
                            HStack(spacing: 8) {
                                Image(systemName: "key.fill")
                                    .foregroundStyle(NeatTheme.brandAmber)
                                Text("系统级文件（\(report.manualItems.count)）— 默认不勾选，勾选后将通过管理员权限清理")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(NeatTheme.brandAmber)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            Divider().opacity(0.45)

                            LazyVStack(spacing: 2) {
                                ForEach(report.manualItems) { item in
                                    let canToggle = !report.app.isSystemApp && item.category != .appBundle
                                    ScannedFileRow(
                                        item: item,
                                        isSelected: selectedIDs.contains(item.id),
                                        allowToggleManual: canToggle,
                                        onToggle: {
                                            guard canToggle else { return }
                                            withAnimation(NeatTheme.snappySpring) {
                                                if selectedIDs.contains(item.id) {
                                                    selectedIDs.remove(item.id)
                                                } else {
                                                    selectedIDs.insert(item.id)
                                                }
                                            }
                                        },
                                        onExclude: {}
                                    )
                                }
                            }
                            .padding(8)
                        }
                        .neatCard(cornerRadius: 14, isHighlighted: true, accent: NeatTheme.brandAmber)
                    }
                }
                .padding(20)
            }

            // Floating Bottom Action Dock
            FloatingBottomDock {
                DeletionModeBar(mode: $deletionMode, compact: true)

                Spacer(minLength: 6)

                HStack(spacing: 5) {
                    Text("已选 \(selectedItems.count) 项")
                        .foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.quaternary)
                    Text(ByteFormat.string(from: selectedSize))
                        .fontWeight(.semibold)
                        .foregroundStyle(deletionMode == .permanentDelete ? NeatTheme.brandCoral : NeatTheme.brandIndigo)
                }
                .font(.caption.monospacedDigit())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .contentTransition(.numericText())
                .animation(NeatTheme.snappySpring, value: selectedSize)

                if report.app.isRunning && !selectedItems.isEmpty {
                    Button("退出并卸载") {
                        onQuitAndUninstall()
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(
                        gradient: deletionMode == .permanentDelete ? NeatTheme.destructiveGradient : NeatTheme.brandGradient
                    ))
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(isDeleting || isQuitting)
                } else {
                    Button(deletionMode == .permanentDelete ? "永久删除" : "卸载选中项") {
                        onUninstall()
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(
                        gradient: deletionMode == .permanentDelete ? NeatTheme.destructiveGradient : NeatTheme.brandGradient
                    ))
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(selectedItems.isEmpty || isDeleting || isQuitting)
                }
            }
        }
    }
}
