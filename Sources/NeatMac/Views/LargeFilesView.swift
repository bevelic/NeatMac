import AppKit
import NeatMacCore
import SwiftUI

struct LargeFilesView: View {
    @Bindable var state: AppState
    @Environment(\.colorScheme) private var colorScheme

    private var maxFileSize: Int64 {
        state.filteredLargeFiles.map(\.size).max() ?? 1
    }

    private var scopeDisplayName: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if state.largeFileRootURL.standardizedFileURL.path == home {
            return "个人目录 (~)"
        }
        return state.largeFileRootURL.lastPathComponent
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NeatTheme.gradient(for: .largeFiles))
                        .frame(width: 42, height: 42)
                        .shadow(color: NeatTheme.brandRose.opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "externaldrive.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("大文件清理")
                        .font(.title2.bold())
                    Text("自动跳过系统文件、.app 应用包与 iCloud 云端占位符，快速找出占用空间的超大个人文件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.hasScannedLargeFiles {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ByteFormat.string(from: state.totalLargeFileSize))
                            .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(NeatTheme.gradient(for: .largeFiles))
                            .contentTransition(.numericText())
                        Text("发现 \(state.largeFiles.count) 个大文件")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }

                Button {
                    Task { await state.scanLargeFiles() }
                } label: {
                    Label(state.hasScannedLargeFiles ? "重新扫描" : "开始扫描", systemImage: "magnifyingglass")
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .largeFiles)))
                .disabled(state.isScanningLargeFiles)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            // Controls bar (Scope + Threshold + Search + Sort)
            HStack(spacing: 10) {
                QuickFolderMenuButton(
                    currentURL: state.largeFileRootURL,
                    accent: NeatTheme.brandRose,
                    panelTitle: "选择要扫描大文件的目录或外接磁盘"
                ) { url in
                    state.largeFileRootURL = url
                    if state.hasScannedLargeFiles {
                        Task { await state.scanLargeFiles() }
                    }
                }

                NeatDropdownButton(
                    title: state.largeFileThreshold.title,
                    icon: "line.3.horizontal.decrease.circle",
                    iconTint: NeatTheme.brandRose
                ) {
                    ForEach(LargeFileThreshold.allCases) { threshold in
                        Button {
                            state.largeFileThreshold = threshold
                            if state.hasScannedLargeFiles {
                                Task { await state.scanLargeFiles() }
                            }
                        } label: {
                            HStack {
                                Text(threshold.title)
                                if state.largeFileThreshold == threshold {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("搜索文件名或路径", text: $state.largeFileSearchQuery)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                    if !state.largeFileSearchQuery.isEmpty {
                        Button {
                            state.largeFileSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.85))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )

                NeatDropdownButton(
                    title: state.largeFileSortOrder.rawValue,
                    icon: "arrow.up.arrow.down",
                    iconTint: NeatTheme.brandRose
                ) {
                    ForEach(LargeFileSortOrder.allCases) { order in
                        Button {
                            withAnimation(NeatTheme.snappySpring) {
                                state.largeFileSortOrder = order
                            }
                        } label: {
                            HStack {
                                Text(order.rawValue)
                                if state.largeFileSortOrder == order {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            if state.isScanningLargeFiles {
                let progressText: String = if let p = state.largeFileScanProgress {
                    p.scannedCount > 0
                        ? "已扫描 \(p.scannedCount) 个文件，发现 \(p.matchedCount) 个大文件（\(ByteFormat.string(from: p.matchedBytes))）· \(p.currentFolder)"
                        : p.currentFolder
                } else {
                    "正在通过 Spotlight 极速索引检索 \(scopeDisplayName)…"
                }
                VStack(spacing: 12) {
                    ScanningRadarView(
                        title: "正在极速扫描大文件",
                        subtitle: progressText,
                        accent: NeatTheme.brandRose,
                        symbol: "externaldrive.fill"
                    )
                    Button("停止扫描") {
                        state.cancelLargeFileScan()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                    .padding(.bottom, 28)
                }
            } else if !state.hasScannedLargeFiles {
                NeatEmptyStateView(
                    icon: "externaldrive.fill",
                    title: "尚未扫描大文件",
                    subtitle: "点击下方按钮，扫描 \(scopeDisplayName) 中除系统与 .app 之外大于 \(state.largeFileThreshold.title) 的文件。",
                    accent: NeatTheme.brandRose,
                    actionTitle: "开始扫描大文件"
                ) {
                    Task { await state.scanLargeFiles() }
                }
            } else if state.largeFiles.isEmpty {
                NeatEmptyStateView(
                    icon: "checkmark.seal.fill",
                    title: "未发现符合条件的大文件",
                    subtitle: "在 \(scopeDisplayName) 中没有找到 \(state.largeFileThreshold.title) 的个人文件，你可以尝试调低大小阈值或切换扫描目录。",
                    accent: NeatTheme.brandEmerald
                )
            } else {
                // Category Filter Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        categoryChip(
                            title: "全部",
                            count: state.largeFiles.count,
                            color: NeatTheme.brandRose,
                            isSelected: state.largeFileCategoryFilter == nil
                        ) {
                            withAnimation(NeatTheme.snappySpring) {
                                state.largeFileCategoryFilter = nil
                            }
                        }

                        ForEach(LargeFileCategory.allCases) { cat in
                            let count = state.largeFiles.filter { $0.category == cat }.count
                            if count > 0 {
                                categoryChip(
                                    title: cat.rawValue,
                                    count: count,
                                    color: NeatTheme.color(for: cat),
                                    icon: cat.systemImage,
                                    isSelected: state.largeFileCategoryFilter == cat
                                ) {
                                    withAnimation(NeatTheme.snappySpring) {
                                        state.largeFileCategoryFilter = (state.largeFileCategoryFilter == cat) ? nil : cat
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
                }

                if state.filteredLargeFiles.isEmpty {
                    NeatEmptyStateView(
                        icon: "line.3.horizontal.decrease.circle",
                        title: "当前筛选条件下无结果",
                        subtitle: "请尝试清空搜索词或切换文件类型筛选。",
                        accent: NeatTheme.brandRose
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(state.filteredLargeFiles) { item in
                                LargeFileRowCard(
                                    item: item,
                                    maxFileSize: maxFileSize,
                                    isSelected: state.selectedLargeFileIDs.contains(item.id),
                                    onToggle: {
                                        withAnimation(NeatTheme.snappySpring) {
                                            if state.selectedLargeFileIDs.contains(item.id) {
                                                state.selectedLargeFileIDs.remove(item.id)
                                            } else {
                                                state.selectedLargeFileIDs.insert(item.id)
                                            }
                                        }
                                    },
                                    onExclude: {
                                        state.addExclusion(kind: .path, value: item.url.path, note: "大文件清理排除")
                                        Task { await state.scanLargeFiles() }
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                    }
                }
            }

            // Floating Bottom Action Dock
            FloatingBottomDock {
                DeletionModeBar(mode: $state.deletionMode)

                Spacer()

                if !state.filteredLargeFiles.isEmpty {
                    HStack(spacing: 8) {
                        Button("全选") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedLargeFileIDs.formUnion(state.filteredLargeFiles.map(\.id))
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(NeatTheme.brandRose)

                        Text("·").foregroundStyle(.quaternary)

                        Button("清空") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedLargeFileIDs.removeAll()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                HStack(spacing: 5) {
                    Text("已选 \(state.selectedLargeFileIDs.count) 项")
                        .foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.quaternary)
                    Text(ByteFormat.string(from: state.selectedLargeFileSize))
                        .fontWeight(.semibold)
                        .foregroundStyle(state.deletionMode == .permanentDelete ? NeatTheme.brandCoral : NeatTheme.brandRose)
                }
                .font(.subheadline.monospacedDigit())
                .contentTransition(.numericText())
                .animation(NeatTheme.snappySpring, value: state.selectedLargeFileSize)

                Button(state.deletionMode == .permanentDelete ? "永久删除选中大文件" : "清理选中大文件") {
                    state.requestCleanLargeFiles()
                }
                .buttonStyle(NeatPrimaryButtonStyle(
                    gradient: state.deletionMode == .permanentDelete ? NeatTheme.destructiveGradient : NeatTheme.gradient(for: .largeFiles)
                ))
                .disabled(state.selectedLargeFileIDs.isEmpty || state.isDeleting)
            }
        }
    }

    private func categoryChip(
        title: String,
        count: Int,
        color: Color,
        icon: String? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                Text("\(count)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule().fill(isSelected ? Color.white.opacity(0.24) : color.opacity(0.14))
                    )
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                Capsule()
                    .fill(isSelected ? AnyShapeStyle(color) : AnyShapeStyle(colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.85)))
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? color : Color.primary.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: isSelected ? color.opacity(0.3) : .clear, radius: 4, y: 2)
        }
        .buttonStyle(.plain)
    }

    private func chooseScanDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择要扫描大文件的目录或磁盘"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = state.largeFileRootURL

        if panel.runModal() == .OK, let url = panel.url {
            state.largeFileRootURL = url
            Task { await state.scanLargeFiles() }
        }
    }
}

private struct LargeFileRowCard: View {
    let item: LargeFileItem
    let maxFileSize: Int64
    let isSelected: Bool
    let onToggle: () -> Void
    let onExclude: () -> Void

    @State private var isHovered = false

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private var relativeRatio: Double {
        guard maxFileSize > 0 else { return 0 }
        return min(1.0, max(0.04, Double(item.size) / Double(maxFileSize)))
    }

    var body: some View {
        let accent = NeatTheme.color(for: item.category)

        HStack(spacing: 12) {
            NeatCheckbox(isChecked: isSelected, accent: accent, action: onToggle)

            FileIconView(url: item.url, size: 30)

            VStack(alignment: .leading, spacing: 3.5) {
                HStack(spacing: 7) {
                    Text(item.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)

                    NeatBadgePill(text: item.category.rawValue, color: accent, icon: item.category.systemImage)

                    Text("修改于 \(Self.dateFormatter.string(from: item.modifiedDate))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Text(item.url.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 10)

            // Relative size visual bar + size text
            VStack(alignment: .trailing, spacing: 4) {
                Text(ByteFormat.string(from: item.size))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(isSelected ? accent : .primary)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(accent.opacity(0.75))
                            .frame(width: geo.size.width * CGFloat(relativeRatio))
                    }
                }
                .frame(width: 78, height: 4.5)
            }

            HStack(spacing: 2) {
                NeatIconActionButton(
                    systemImage: "shield.slash",
                    helpText: "加入排除列表",
                    tint: NeatTheme.brandAmber,
                    action: onExclude
                )

                NeatIconActionButton(
                    systemImage: "magnifyingglass",
                    helpText: "在 Finder 中显示",
                    tint: accent,
                    action: { RunningAppController.revealInFinder(item.url) }
                )
            }
            .opacity(isHovered ? 1.0 : 0.6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .neatCard(cornerRadius: 12, isHighlighted: isSelected || isHovered, accent: accent)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}
