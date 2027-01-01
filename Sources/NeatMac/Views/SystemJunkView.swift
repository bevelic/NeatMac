import NeatMacCore
import SwiftUI

struct SystemJunkView: View {
    @Bindable var state: AppState
    @State private var expandedCategories: Set<JunkCategory> = [.userCaches, .developerJunk]

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NeatTheme.gradient(for: .systemJunk))
                        .frame(width: 42, height: 42)
                        .shadow(color: NeatTheme.brandEmerald.opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "sparkles")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("系统垃圾清理", "System Junk"))
                        .font(.title2.bold())
                    Text(L10n.t("扫描用户缓存、应用日志、废纸篓与开发构建缓存，按分类勾选清理。", "Scan user caches, app logs, Trash, and build caches by category."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.hasScannedJunk {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ByteFormat.string(from: state.totalJunkSize))
                            .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(NeatTheme.gradient(for: .systemJunk))
                            .contentTransition(.numericText())
                        Text(L10n.t("可释放空间", "Reclaimable"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }

                Button {
                    Task { await state.scanSystemJunk() }
                } label: {
                    Label(state.hasScannedJunk ? L10n.t("重新扫描", "Rescan") : L10n.t("开始扫描", "Scan"), systemImage: "sparkles")
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .systemJunk)))
                .disabled(state.isScanningJunk)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            if state.isScanningJunk {
                ScanningRadarView(
                    title: L10n.t("正在扫描系统垃圾", "Scanning System Junk"),
                    subtitle: L10n.t("正在检查用户缓存、应用日志、废纸篓及开发缓存…", "Checking user caches, logs, Trash, and developer caches…"),
                    accent: NeatTheme.brandEmerald,
                    symbol: "sparkles"
                )
            } else if !state.hasScannedJunk {
                NeatEmptyStateView(
                    icon: "sparkles",
                    title: L10n.t("尚未扫描系统垃圾", "No System Junk Scan Yet"),
                    subtitle: L10n.t("扫描用户缓存、应用日志、废纸篓及开发缓存。", "Scan user caches, app logs, Trash, and developer caches."),
                    accent: NeatTheme.brandEmerald,
                    actionTitle: L10n.t("开始扫描垃圾", "Scan System Junk")
                ) {
                    Task { await state.scanSystemJunk() }
                }
            } else {
                ScrollView {
                    VStack(spacing: 14) {
                        // 4 Summary Cards
                        HStack(spacing: 12) {
                            ForEach(state.junkGroups) { group in
                                JunkSummaryCard(
                                    group: group,
                                    isExpanded: expandedCategories.contains(group.category)
                                ) {
                                    withAnimation(NeatTheme.snappySpring) {
                                        if expandedCategories.contains(group.category) {
                                            expandedCategories.remove(group.category)
                                        } else {
                                            expandedCategories.insert(group.category)
                                        }
                                    }
                                }
                            }
                        }

                        // Expandable Category Cards
                        ForEach(state.junkGroups) { group in
                            JunkCategoryCard(
                                group: group,
                                isExpanded: expandedCategories.contains(group.category),
                                selectedIDs: $state.selectedJunkIDs,
                                onToggleExpand: {
                                    withAnimation(NeatTheme.snappySpring) {
                                        if expandedCategories.contains(group.category) {
                                            expandedCategories.remove(group.category)
                                        } else {
                                            expandedCategories.insert(group.category)
                                        }
                                    }
                                },
                                onExclude: { item in
                                    state.addExclusion(kind: .path, value: item.url.path, note: "系统垃圾排除")
                                    Task { await state.scanSystemJunk() }
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                }
            }

            // Floating Bottom Action Dock
            FloatingBottomDock {
                DeletionModeBar(mode: $state.deletionMode)

                Spacer()

                if !state.junkGroups.flatMap(\.items).isEmpty {
                    HStack(spacing: 8) {
                        Button("全选") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedJunkIDs = Set(state.junkGroups.flatMap(\.items).map(\.id))
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(NeatTheme.brandEmerald)

                        Text("·").foregroundStyle(.quaternary)

                        Button("清空") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedJunkIDs.removeAll()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                HStack(spacing: 5) {
                    Text("已选 \(state.selectedJunkIDs.count) 项")
                        .foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.quaternary)
                    Text(ByteFormat.string(from: state.selectedJunkSize))
                        .fontWeight(.semibold)
                        .foregroundStyle(state.deletionMode == .permanentDelete ? NeatTheme.brandCoral : NeatTheme.brandEmerald)
                }
                .font(.subheadline.monospacedDigit())
                .contentTransition(.numericText())
                .animation(NeatTheme.snappySpring, value: state.selectedJunkSize)

                Button(state.deletionMode == .permanentDelete ? "永久删除选中垃圾" : "清理选中垃圾") {
                    state.requestCleanSystemJunk()
                }
                .buttonStyle(NeatPrimaryButtonStyle(
                    gradient: state.deletionMode == .permanentDelete ? NeatTheme.destructiveGradient : NeatTheme.gradient(for: .systemJunk)
                ))
                .disabled(state.selectedJunkIDs.isEmpty || state.isDeleting)
            }
        }
    }
}

private struct JunkSummaryCard: View {
    let group: JunkCategoryGroup
    let isExpanded: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let color = NeatTheme.color(for: group.category)

        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(color.opacity(0.14))
                            .frame(width: 28, height: 28)
                        Image(systemName: group.category.systemImage)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(color)
                    }
                    Spacer()
                    NeatBadgePill(text: "\(group.items.count) 项", color: color)
                }

                Text(group.category.rawValue)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text(group.permissionDenied ? "需磁盘权限" : ByteFormat.string(from: group.totalSize))
                    .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(group.permissionDenied ? NeatTheme.brandAmber : .primary)
                    .contentTransition(.numericText())
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .neatCard(cornerRadius: 14, isHighlighted: isExpanded || isHovered, accent: color)
            .scaleEffect(isHovered ? 1.015 : 1.0)
            .animation(NeatTheme.snappySpring, value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct JunkCategoryCard: View {
    let group: JunkCategoryGroup
    let isExpanded: Bool
    @Binding var selectedIDs: Set<String>
    let onToggleExpand: () -> Void
    let onExclude: (JunkItem) -> Void

    @State private var isHeaderHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var itemIDs: Set<String> {
        Set(group.items.map(\.id))
    }

    private var allSelected: Bool {
        !itemIDs.isEmpty && itemIDs.isSubset(of: selectedIDs)
    }

    var body: some View {
        let color = NeatTheme.color(for: group.category)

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

                NeatCheckbox(
                    isChecked: allSelected,
                    accent: color,
                    isDisabled: group.items.isEmpty
                ) {
                    withAnimation(NeatTheme.snappySpring) {
                        if allSelected {
                            selectedIDs.subtract(itemIDs)
                        } else {
                            selectedIDs.formUnion(itemIDs)
                        }
                    }
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(color.opacity(0.14))
                        .frame(width: 30, height: 30)
                    Image(systemName: group.category.systemImage)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(color)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(group.category.rawValue)
                        .font(.subheadline.weight(.semibold))
                    Text(group.category.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(ByteFormat.string(from: group.totalSize))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(color)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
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

                if group.permissionDenied {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.shield.fill")
                            .font(.title3)
                            .foregroundStyle(NeatTheme.brandAmber)
                        Text("读取该目录需要「完全磁盘访问权限」，你可以手动前往系统设置授权（NeatMac 不会请求 root 提权）。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("打开系统设置") {
                            RunningAppController.openFullDiskAccessSettings()
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                    }
                    .padding(14)
                } else if group.items.isEmpty {
                    Text("该分类下暂无可清理项目。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                } else {
                    VStack(spacing: 2) {
                        ForEach(group.items) { item in
                            JunkItemRowView(
                                item: item,
                                accent: color,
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
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
            }
        }
        .neatCard(cornerRadius: 14)
    }
}

private struct JunkItemRowView: View {
    let item: JunkItem
    let accent: Color
    let isSelected: Bool
    let onToggle: () -> Void
    let onExclude: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 10) {
            Spacer().frame(width: 16)

            NeatCheckbox(isChecked: isSelected, accent: accent, action: onToggle)

            FileIconView(url: item.url, size: 22)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 7) {
                    Text(item.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)

                    if !item.detail.isEmpty {
                        NeatBadgePill(text: item.detail, color: accent)
                    }
                }

                Text(item.url.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            Text(ByteFormat.string(from: item.size))
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)

            HStack(spacing: 2) {
                NeatIconActionButton(
                    systemImage: "shield.slash",
                    helpText: "加入排除列表",
                    tint: NeatTheme.brandAmber,
                    action: onExclude
                )

                NeatIconActionButton(
                    systemImage: "magnifyingglass",
                    helpText: "在访达中显示",
                    tint: accent,
                    action: { RunningAppController.revealInFinder(item.url) }
                )
            }
            .opacity(isHovered ? 1.0 : 0.55)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isHovered
                      ? (colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.035))
                      : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggle)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}
