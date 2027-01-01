import NeatMacCore
import SwiftUI

struct LeftoverCleanerView: View {
    @Bindable var state: AppState
    @State private var expandedGroups: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NeatTheme.gradient(for: .leftovers))
                        .frame(width: 42, height: 42)
                        .shadow(color: NeatTheme.brandViolet.opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "doc.badge.ellipsis")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("残留文件清理", "App Leftovers"))
                        .font(.title2.bold())
                    Text(L10n.t("对照已安装应用，找出已卸载软件遗留的配置与缓存文件。", "Find orphaned preferences and caches left behind by uninstalled apps."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.hasScannedLeftovers {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ByteFormat.string(from: state.totalLeftoverSize))
                            .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(NeatTheme.gradient(for: .leftovers))
                            .contentTransition(.numericText())
                        Text(L10n.t("发现 \(state.leftoverGroups.count) 组残留", "\(state.leftoverGroups.count) leftover groups"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }

                Button {
                    Task {
                        await state.scanLeftovers()
                        withAnimation(NeatTheme.snappySpring) {
                            expandedGroups = Set(state.leftoverGroups.prefix(3).map(\.id))
                        }
                    }
                } label: {
                    Label(state.hasScannedLeftovers ? L10n.t("重新扫描", "Rescan") : L10n.t("开始扫描", "Scan"), systemImage: "magnifyingglass")
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .leftovers)))
                .disabled(state.isScanningLeftovers)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            if state.isScanningLeftovers {
                ScanningRadarView(
                    title: L10n.t("正在扫描残留文件", "Scanning App Leftovers"),
                    subtitle: L10n.t("正在对照已安装应用，查找遗留的缓存与配置文件…", "Checking for leftover caches and preferences from uninstalled apps…"),
                    accent: NeatTheme.brandViolet,
                    symbol: "doc.badge.ellipsis"
                )
            } else if !state.hasScannedLeftovers {
                NeatEmptyStateView(
                    icon: "doc.badge.ellipsis",
                    title: L10n.t("尚未扫描残留文件", "No Leftover Scan Yet"),
                    subtitle: L10n.t("扫描已卸载应用在 ~/Library 与系统缓存中遗留的文件。", "Scan for orphaned files left by uninstalled apps in ~/Library and caches."),
                    accent: NeatTheme.brandViolet,
                    actionTitle: L10n.t("开始扫描残留", "Scan Leftovers")
                ) {
                    Task {
                        await state.scanLeftovers()
                        withAnimation(NeatTheme.snappySpring) {
                            expandedGroups = Set(state.leftoverGroups.prefix(3).map(\.id))
                        }
                    }
                }
            } else if state.leftoverGroups.isEmpty {
                NeatEmptyStateView(
                    icon: "checkmark.seal.fill",
                    title: L10n.t("未发现残留文件", "No Leftovers Found"),
                    subtitle: L10n.t("未检测到已卸载应用的残留文件。", "No orphaned files from uninstalled apps were detected."),
                    accent: NeatTheme.brandEmerald
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(state.leftoverGroups) { group in
                            LeftoverGroupCard(
                                group: group,
                                isExpanded: expandedGroups.contains(group.id),
                                selectedIDs: $state.selectedLeftoverIDs,
                                onToggleExpand: {
                                    withAnimation(NeatTheme.snappySpring) {
                                        if expandedGroups.contains(group.id) {
                                            expandedGroups.remove(group.id)
                                        } else {
                                            expandedGroups.insert(group.id)
                                        }
                                    }
                                },
                                onExcludeGroup: {
                                    state.addExclusion(kind: .bundleIdentifier, value: group.sourceIdentifier, note: "残留清理排除")
                                    Task { await state.scanLeftovers() }
                                },
                                onExcludeItem: { item in
                                    state.addExclusion(kind: .path, value: item.url.path, note: "残留清理排除")
                                    Task { await state.scanLeftovers() }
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

                if !state.leftoverGroups.isEmpty {
                    HStack(spacing: 8) {
                        Button("全选") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedLeftoverIDs = Set(state.leftoverGroups.flatMap(\.items).map(\.id))
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(NeatTheme.brandViolet)

                        Text("·").foregroundStyle(.quaternary)

                        Button("清空") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedLeftoverIDs.removeAll()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 5) {
                    Text("已选 \(state.selectedLeftoverIDs.count) 项")
                        .foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.quaternary)
                    Text(ByteFormat.string(from: state.selectedLeftoverSize))
                        .fontWeight(.semibold)
                        .foregroundStyle(state.deletionMode == .permanentDelete ? NeatTheme.brandCoral : NeatTheme.brandViolet)
                }
                .font(.subheadline.monospacedDigit())
                .contentTransition(.numericText())
                .animation(NeatTheme.snappySpring, value: state.selectedLeftoverSize)

                Button(state.deletionMode == .permanentDelete ? "永久删除选中残留" : "清理选中残留") {
                    state.requestCleanLeftovers()
                }
                .buttonStyle(NeatPrimaryButtonStyle(
                    gradient: state.deletionMode == .permanentDelete ? NeatTheme.destructiveGradient : NeatTheme.gradient(for: .leftovers)
                ))
                .disabled(state.selectedLeftoverIDs.isEmpty || state.isDeleting)
            }
        }
    }
}

private struct LeftoverGroupCard: View {
    let group: LeftoverGroup
    let isExpanded: Bool
    @Binding var selectedIDs: Set<String>
    let onToggleExpand: () -> Void
    let onExcludeGroup: () -> Void
    let onExcludeItem: (LeftoverItem) -> Void

    @State private var isHeaderHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var groupIDs: Set<String> {
        Set(group.items.map(\.id))
    }

    private var allSelected: Bool {
        !groupIDs.isEmpty && groupIDs.isSubset(of: selectedIDs)
    }

    private var selectedCountInGroup: Int {
        groupIDs.intersection(selectedIDs).count
    }

    var body: some View {
        VStack(spacing: 0) {
            // Card Header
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
                    accent: NeatTheme.brandViolet
                ) {
                    withAnimation(NeatTheme.snappySpring) {
                        if allSelected {
                            selectedIDs.subtract(groupIDs)
                        } else {
                            selectedIDs.formUnion(groupIDs)
                        }
                    }
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(NeatTheme.brandViolet.opacity(0.13))
                        .frame(width: 30, height: 30)
                    Image(systemName: "folder.badge.questionmark")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(NeatTheme.brandViolet)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text(group.sourceIdentifier)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)

                        NeatBadgePill(
                            text: selectedCountInGroup > 0
                                ? "已选 \(selectedCountInGroup)/\(group.items.count) 项"
                                : "\(group.items.count) 项",
                            color: selectedCountInGroup > 0 ? NeatTheme.brandViolet : .secondary
                        )
                    }
                }

                Spacer()

                Button {
                    onExcludeGroup()
                } label: {
                    Label("排除此来源", systemImage: "shield.slash")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(isHeaderHovered ? 0.06 : 0.03), in: Capsule())
                }
                .buttonStyle(.plain)
                .opacity(isHeaderHovered ? 1.0 : 0.72)

                Text(ByteFormat.string(from: group.totalSize))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(selectedCountInGroup > 0 ? NeatTheme.brandViolet : .primary)
                    .frame(minWidth: 72, alignment: .trailing)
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
                withAnimation(.easeOut(duration: 0.14)) {
                    isHeaderHovered = hovering
                }
            }

            if isExpanded {
                Divider().opacity(0.45)

                VStack(spacing: 2) {
                    ForEach(group.items) { item in
                        LeftoverItemRowView(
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
                            onExclude: { onExcludeItem(item) }
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .neatCard(cornerRadius: 14, isHighlighted: selectedCountInGroup > 0, accent: NeatTheme.brandViolet)
    }
}

private struct LeftoverItemRowView: View {
    let item: LeftoverItem
    let isSelected: Bool
    let onToggle: () -> Void
    let onExclude: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 10) {
            Spacer().frame(width: 16)

            NeatCheckbox(
                isChecked: isSelected,
                accent: NeatTheme.color(for: item.locationCategory),
                action: onToggle
            )

            FileIconView(url: item.url, size: 22)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 7) {
                    Text(item.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)

                    NeatBadgePill(
                        text: item.locationCategory.rawValue,
                        color: NeatTheme.color(for: item.locationCategory)
                    )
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
                    tint: NeatTheme.brandViolet,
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
