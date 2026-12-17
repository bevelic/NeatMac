import AppKit
import NeatMacCore
import SwiftUI

struct SpaceExplorerView: View {
    @Bindable var state: AppState

    private var totalListedBytes: Int64 {
        state.spaceExplorerEntries.reduce(0) { $0 + $1.size }
    }

    private var maxEntryBytes: Int64 {
        state.spaceExplorerEntries.map(\.size).max() ?? 1
    }

    private var breadcrumbs: [URL] {
        var list: [URL] = []
        var cursor = state.spaceExplorerCurrentURL.standardizedFileURL
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL

        while true {
            list.append(cursor)
            if cursor.path == home.path || cursor.path == "/" { break }
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path { break }
            cursor = parent
        }
        return list.reversed()
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NeatTheme.gradient(for: .spaceExplorer))
                        .frame(width: 42, height: 42)
                        .shadow(color: NeatTheme.brandTeal.opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "chart.bar.doc.horizontal.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("空间分析")
                        .font(.title2.bold())
                    Text("逐层分析文件夹占用体积，点击任意文件夹即可下钻定位空间大户。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.hasScannedSpace {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ByteFormat.string(from: totalListedBytes))
                            .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(NeatTheme.gradient(for: .spaceExplorer))
                            .contentTransition(.numericText())
                        Text("当前目录 \(state.spaceExplorerEntries.count) 项")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }

                Button {
                    chooseFolder()
                } label: {
                    Label("选择目录…", systemImage: "folder.badge.plus")
                }
                .buttonStyle(NeatSecondaryButtonStyle())

                Button {
                    Task { await state.scanSpaceExplorer() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .spaceExplorer)))
                .disabled(state.isScanningSpace)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            // Breadcrumb bar
            HStack(spacing: 6) {
                let parentURL = state.spaceExplorerCurrentURL.deletingLastPathComponent()
                let canGoUp = parentURL.path != state.spaceExplorerCurrentURL.path

                Button {
                    Task { await state.scanSpaceExplorer(directory: parentURL) }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(NeatSecondaryButtonStyle())
                .disabled(!canGoUp || state.isScanningSpace)
                .help("返回上一级目录")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(breadcrumbs.enumerated()), id: \.offset) { idx, url in
                            if idx > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            let isLast = idx == breadcrumbs.count - 1
                            Button {
                                Task { await state.scanSpaceExplorer(directory: url) }
                            } label: {
                                Text(displayTitle(for: url))
                                    .font(.caption.weight(isLast ? .semibold : .medium))
                                    .foregroundStyle(isLast ? NeatTheme.brandTeal : .secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(
                                        isLast ? NeatTheme.brandTeal.opacity(0.12) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            if state.isScanningSpace {
                ScanningRadarView(
                    title: "正在分析目录占用",
                    subtitle: "正在并发计算 \(displayTitle(for: state.spaceExplorerCurrentURL)) 中各项的磁盘占用…",
                    accent: NeatTheme.brandTeal,
                    symbol: "chart.bar.doc.horizontal.fill"
                )
            } else if !state.hasScannedSpace {
                NeatEmptyStateView(
                    icon: "chart.bar.doc.horizontal.fill",
                    title: "开始分析磁盘空间",
                    subtitle: "点击下方按钮分析当前目录占用排行，支持点击文件夹逐层深入查看。",
                    accent: NeatTheme.brandTeal,
                    actionTitle: "分析个人目录 (~)"
                ) {
                    Task { await state.scanSpaceExplorer() }
                }
            } else if state.spaceExplorerEntries.isEmpty {
                NeatEmptyStateView(
                    icon: "folder",
                    title: "此目录为空",
                    subtitle: "当前文件夹中没有可见的子项目。",
                    accent: NeatTheme.brandTeal
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(state.spaceExplorerEntries) { entry in
                            SpaceEntryRowCard(
                                entry: entry,
                                totalBytes: max(totalListedBytes, 1),
                                maxEntryBytes: max(maxEntryBytes, 1),
                                canDelete: !state.safetyPolicy.isProtectedCoreUserPath(entry.url) && !state.safetyPolicy.isSystemManagedPath(entry.url),
                                onDrillDown: {
                                    guard entry.canDrillDown else { return }
                                    Task { await state.scanSpaceExplorer(directory: entry.url) }
                                },
                                onDelete: {
                                    state.requestDeleteSpaceEntry(entry)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
        }
        .task {
            if !state.hasScannedSpace {
                await state.scanSpaceExplorer()
            }
        }
    }

    private func displayTitle(for url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if url.standardizedFileURL.path == home { return "个人目录 (~)" }
        if url.path == "/" { return "Macintosh HD" }
        return url.lastPathComponent
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择要分析空间的目录或磁盘"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = state.spaceExplorerCurrentURL
        if panel.runModal() == .OK, let url = panel.url {
            Task { await state.scanSpaceExplorer(directory: url) }
        }
    }
}

private struct SpaceEntryRowCard: View {
    let entry: SpaceExplorerEntry
    let totalBytes: Int64
    let maxEntryBytes: Int64
    let canDelete: Bool
    let onDrillDown: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private var sharePercent: Double {
        Double(entry.size) / Double(totalBytes)
    }

    private var barRatio: Double {
        min(1.0, max(0.03, Double(entry.size) / Double(maxEntryBytes)))
    }

    var body: some View {
        let accent: Color = sharePercent > 0.35 ? NeatTheme.brandRose : (entry.isDirectory ? NeatTheme.brandTeal : NeatTheme.brandIndigo)

        HStack(spacing: 12) {
            FileIconView(url: entry.url, size: 30)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(entry.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)

                    if entry.canDrillDown {
                        NeatBadgePill(text: "\(entry.childCount) 项", color: accent)
                    } else if entry.isPackage {
                        NeatBadgePill(text: "软件包", color: NeatTheme.brandIndigo)
                    }

                    Text(String(format: "%.1f%%", sharePercent * 100))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.07))
                        Capsule()
                            .fill(LinearGradient(colors: [accent, accent.opacity(0.6)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * CGFloat(barRatio))
                    }
                }
                .frame(height: 5.5)
            }

            Spacer(minLength: 10)

            Text(ByteFormat.string(from: entry.size))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
                .frame(minWidth: 74, alignment: .trailing)

            HStack(spacing: 2) {
                NeatIconActionButton(systemImage: "magnifyingglass", helpText: "在 Finder 中显示", tint: accent) {
                    RunningAppController.revealInFinder(entry.url)
                }

                if canDelete {
                    NeatIconActionButton(systemImage: "trash", helpText: "移到废纸篓 / 删除", tint: NeatTheme.brandCoral, action: onDelete)
                }

                if entry.canDrillDown {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(isHovered ? accent : Color.secondary.opacity(0.45))
                        .frame(width: 20)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .neatCard(cornerRadius: 12, isHighlighted: isHovered, accent: accent)
        .contentShape(Rectangle())
        .onTapGesture {
            if entry.canDrillDown {
                onDrillDown()
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) { isHovered = hovering }
        }
    }
}
