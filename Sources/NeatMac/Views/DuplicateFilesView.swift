import AppKit
import NeatMacCore
import SwiftUI

struct DuplicateFilesView: View {
    @Bindable var state: AppState
    @State private var expandedGroups: Set<String> = []

    private var scopeTitle: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if state.duplicateRootURL.standardizedFileURL.path == home { return "个人目录 (~)" }
        return state.duplicateRootURL.lastPathComponent
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NeatTheme.gradient(for: .duplicates))
                        .frame(width: 42, height: 42)
                        .shadow(color: NeatTheme.accent(for: .duplicates).opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "doc.on.doc.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("重复文件查找")
                        .font(.title2.bold())
                    Text("通过文件大小、快速指纹与 SHA-256 全量哈希三阶段比对，100% 精确识别完全相同的副本。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.hasScannedDuplicates {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ByteFormat.string(from: state.totalDuplicateReclaimableSize))
                            .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(NeatTheme.gradient(for: .duplicates))
                            .contentTransition(.numericText())
                        Text("发现 \(state.duplicateGroups.count) 组重复（可释放）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }

                Button {
                    Task {
                        await state.scanDuplicates()
                        withAnimation(NeatTheme.snappySpring) {
                            expandedGroups = Set(state.duplicateGroups.prefix(4).map(\.id))
                        }
                    }
                } label: {
                    Label(state.hasScannedDuplicates ? "重新扫描" : "开始扫描", systemImage: "magnifyingglass")
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .duplicates)))
                .disabled(state.isScanningDuplicates)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            // Controls bar
            HStack(spacing: 10) {
                QuickFolderMenuButton(
                    currentURL: state.duplicateRootURL,
                    accent: NeatTheme.accent(for: .duplicates),
                    panelTitle: "选择要扫描重复文件的目录"
                ) { url in
                    state.duplicateRootURL = url
                    state.hasScannedDuplicates = false
                    state.duplicateGroups = []
                    state.selectedDuplicateIDs = []
                }

                NeatDropdownButton(
                    title: state.duplicateMinSize.title,
                    icon: "line.3.horizontal.decrease.circle",
                    iconTint: NeatTheme.accent(for: .duplicates)
                ) {
                    ForEach(DuplicateMinSize.allCases) { item in
                        Button {
                            state.duplicateMinSize = item
                        } label: {
                            Label(
                                item.title,
                                systemImage: state.duplicateMinSize == item ? "circle.inset.filled" : "circle"
                            )
                        }
                    }
                }

                Spacer()

                if !state.duplicateGroups.isEmpty {
                    NeatDropdownButton(
                        title: "智能勾选副本",
                        icon: "wand.and.stars",
                        iconTint: NeatTheme.accent(for: .duplicates)
                    ) {
                        Button("每组保留最早文件，勾选其余副本") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.smartSelectDuplicates(keepOldest: true)
                            }
                        }
                        Button("每组保留最新文件，勾选其余副本") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.smartSelectDuplicates(keepOldest: false)
                            }
                        }
                        Divider()
                        Button("清空全部勾选") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedDuplicateIDs.removeAll()
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            if state.isScanningDuplicates {
                let msg = state.duplicateScanProgress.map { "\($0.stageTitle) 已检视 \($0.scannedCount) 个文件" } ?? "正在扫描重复文件…"
                VStack(spacing: 12) {
                    ScanningRadarView(
                        title: "正在查找重复文件",
                        subtitle: msg,
                        accent: NeatTheme.accent(for: .duplicates),
                        symbol: "doc.on.doc.fill"
                    )
                    Button("停止扫描") {
                        state.cancelDuplicateScan()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                    .padding(.bottom, 28)
                }
            } else if !state.hasScannedDuplicates {
                NeatEmptyStateView(
                    icon: "doc.on.doc.fill",
                    title: "查找内容完全相同的重复文件",
                    subtitle: "通过 SHA-256 比对文件内容，所有结果默认不勾选。",
                    accent: NeatTheme.accent(for: .duplicates),
                    actionTitle: "扫描 \(scopeTitle)"
                ) {
                    Task {
                        await state.scanDuplicates()
                        withAnimation(NeatTheme.snappySpring) {
                            expandedGroups = Set(state.duplicateGroups.prefix(4).map(\.id))
                        }
                    }
                }
            } else if state.duplicateGroups.isEmpty {
                NeatEmptyStateView(
                    icon: "checkmark.seal.fill",
                    title: "未发现重复文件",
                    subtitle: "在 \(scopeTitle) 中没有找到 \(state.duplicateMinSize.title) 的完全重复文件。",
                    accent: NeatTheme.brandEmerald
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(state.duplicateGroups) { group in
                            DuplicateGroupCard(
                                group: group,
                                isExpanded: expandedGroups.contains(group.id),
                                selectedIDs: $state.selectedDuplicateIDs
                            ) {
                                withAnimation(NeatTheme.snappySpring) {
                                    if expandedGroups.contains(group.id) {
                                        expandedGroups.remove(group.id)
                                    } else {
                                        expandedGroups.insert(group.id)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }

            FloatingBottomDock {
                DeletionModeBar(mode: $state.deletionMode)

                Spacer()

                if !state.duplicateGroups.isEmpty {
                    HStack(spacing: 8) {
                        Button("全选") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.smartSelectDuplicates(keepOldest: true)
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(NeatTheme.accent(for: .duplicates))
                        .help("每组保留最早版本，勾选其余重复副本")

                        Text("·").foregroundStyle(.quaternary)

                        Button("清空") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedDuplicateIDs.removeAll()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                HStack(spacing: 5) {
                    Text("已选 \(state.selectedDuplicateIDs.count) 个副本")
                        .foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.quaternary)
                    Text(ByteFormat.string(from: state.selectedDuplicateSize))
                        .fontWeight(.semibold)
                        .foregroundStyle(state.deletionMode == .permanentDelete ? NeatTheme.brandCoral : NeatTheme.accent(for: .duplicates))
                }
                .font(.subheadline.monospacedDigit())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .contentTransition(.numericText())

                Button(state.deletionMode == .permanentDelete ? "永久删除选中副本" : "清理选中副本") {
                    state.requestCleanDuplicates()
                }
                .buttonStyle(NeatPrimaryButtonStyle(
                    gradient: state.deletionMode == .permanentDelete ? NeatTheme.destructiveGradient : NeatTheme.gradient(for: .duplicates)
                ))
                .fixedSize(horizontal: true, vertical: false)
                .disabled(state.selectedDuplicateIDs.isEmpty || state.isDeleting)
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择要查找重复文件的目录"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = state.duplicateRootURL
        if panel.runModal() == .OK, let url = panel.url {
            state.duplicateRootURL = url
            Task {
                await state.scanDuplicates()
                withAnimation(NeatTheme.snappySpring) {
                    expandedGroups = Set(state.duplicateGroups.prefix(4).map(\.id))
                }
            }
        }
    }
}

private struct DuplicateGroupCard: View {
    let group: DuplicateFileGroup
    let isExpanded: Bool
    @Binding var selectedIDs: Set<String>
    let onToggleExpand: () -> Void

    @State private var isHeaderHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    var body: some View {
        let accent = NeatTheme.accent(for: .duplicates)

        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Button(action: onToggleExpand) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .animation(NeatTheme.snappySpring, value: isExpanded)
                }
                .buttonStyle(.plain)

                if let first = group.items.first {
                    FileIconView(url: first.url, size: 26)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text(group.displayName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        NeatBadgePill(text: "\(group.items.count) 份相同", color: accent)
                        Text("单份 \(ByteFormat.string(from: group.fileSize))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text("SHA-256: \(group.id.prefix(16))…")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 1) {
                    Text("可省 \(ByteFormat.string(from: group.reclaimableBytes))")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                isHeaderHovered
                    ? (colorScheme == .dark ? Color.white.opacity(0.035) : Color.black.opacity(0.025))
                    : Color.clear
            )
            .contentShape(Rectangle())
            .onTapGesture(perform: onToggleExpand)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) { isHeaderHovered = hovering }
            }

            if isExpanded {
                Divider().opacity(0.45)

                VStack(spacing: 4) {
                    ForEach(Array(group.items.enumerated()), id: \.element.id) { idx, entry in
                        let isSelected = selectedIDs.contains(entry.id)
                        HStack(spacing: 10) {
                            Spacer().frame(width: 14)
                            NeatCheckbox(isChecked: isSelected, accent: accent) {
                                withAnimation(NeatTheme.snappySpring) {
                                    if isSelected {
                                        selectedIDs.remove(entry.id)
                                    } else {
                                        selectedIDs.insert(entry.id)
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(entry.name)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    if idx == 0 {
                                        NeatBadgePill(text: "最早版本", color: NeatTheme.brandEmerald)
                                    }
                                    Text(Self.dateFormatter.string(from: entry.modifiedDate))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Text(entry.url.path)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer()

                            NeatIconActionButton(systemImage: "magnifyingglass", helpText: "在访达中显示", tint: accent) {
                                RunningAppController.revealInFinder(entry.url)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(NeatTheme.snappySpring) {
                                if isSelected {
                                    selectedIDs.remove(entry.id)
                                } else {
                                    selectedIDs.insert(entry.id)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .neatCard(cornerRadius: 14)
    }
}
