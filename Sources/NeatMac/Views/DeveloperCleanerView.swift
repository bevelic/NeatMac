import NeatMacCore
import SwiftUI

struct DeveloperCleanerView: View {
    @Bindable var state: AppState
    @State private var expandedCategories: Set<DevJunkCategory> = [.xcode, .devToolCaches, .rustTargets, .nodeModules]

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NeatTheme.gradient(for: .developerCleaner))
                        .frame(width: 42, height: 42)
                        .shadow(color: NeatTheme.accent(for: .developerCleaner).opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "hammer.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("开发垃圾清理", "Developer Cleaner"))
                        .font(.title2.bold())
                    Text(L10n.t("扫描 Xcode、Homebrew、Node / npm / pnpm、Gradle / Maven / Cargo、AI / Docker 缓存及项目 target / node_modules。", "Scan Xcode, Homebrew, Node, Gradle, Cargo, AI/Docker caches, target, and node_modules."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.hasScannedDevJunk {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ByteFormat.string(from: state.totalDevJunkSize))
                            .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(NeatTheme.gradient(for: .developerCleaner))
                            .contentTransition(.numericText())
                        Text(L10n.t("发现开发垃圾", "Developer Junk"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }

                Button {
                    Task { await state.scanDeveloperJunk() }
                } label: {
                    Label(state.hasScannedDevJunk ? L10n.t("重新扫描", "Rescan") : L10n.t("开始扫描", "Scan"), systemImage: "hammer.fill")
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .developerCleaner)))
                .disabled(state.isScanningDevJunk)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            if state.isScanningDevJunk {
                ScanningRadarView(
                    title: L10n.t("正在扫描开发缓存与构建产物", "Scanning Developer Caches"),
                    subtitle: L10n.t("正在检查 Xcode、Homebrew、Node、Gradle、Cargo、AI / Docker 及项目构建目录…", "Checking Xcode, Homebrew, Node, Gradle, Cargo, and project build folders…"),
                    accent: NeatTheme.accent(for: .developerCleaner),
                    symbol: "hammer.fill"
                )
            } else if !state.hasScannedDevJunk {
                NeatEmptyStateView(
                    icon: "hammer.fill",
                    title: L10n.t("尚未扫描开发垃圾", "No Developer Scan Yet"),
                    subtitle: L10n.t("扫描 Xcode DerivedData、Rust target、node_modules 与包管理器缓存。", "Scan Xcode DerivedData, Rust target, node_modules, and package caches."),
                    accent: NeatTheme.accent(for: .developerCleaner),
                    actionTitle: L10n.t("开始扫描开发垃圾", "Scan Developer Junk")
                ) {
                    Task { await state.scanDeveloperJunk() }
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        // Top non-empty summary chips
                        let nonEmpty = state.devJunkGroups.filter { $0.totalSize > 0 }
                        if !nonEmpty.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(nonEmpty) { group in
                                        let color = NeatTheme.color(for: group.category)
                                        Button {
                                            withAnimation(NeatTheme.snappySpring) {
                                                if expandedCategories.contains(group.category) {
                                                    expandedCategories.remove(group.category)
                                                } else {
                                                    expandedCategories.insert(group.category)
                                                }
                                            }
                                        } label: {
                                            HStack(spacing: 8) {
                                                Image(systemName: group.category.systemImage)
                                                    .foregroundStyle(color)
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text(group.category.rawValue)
                                                        .font(.caption2.weight(.medium))
                                                        .foregroundStyle(.secondary)
                                                    Text(ByteFormat.string(from: group.totalSize))
                                                        .font(.subheadline.weight(.bold).monospacedDigit())
                                                        .foregroundStyle(.primary)
                                                }
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .neatCard(cornerRadius: 11, isHighlighted: expandedCategories.contains(group.category), accent: color)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        ForEach(state.devJunkGroups) { group in
                            DevJunkCategoryCard(
                                group: group,
                                isExpanded: expandedCategories.contains(group.category),
                                selectedIDs: $state.selectedDevJunkIDs,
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
                                    state.addExclusion(kind: .path, value: item.url.path, note: "开发清理排除")
                                    Task { await state.scanDeveloperJunk() }
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }

            FloatingBottomDock {
                DeletionModeBar(mode: $state.deletionMode)

                Spacer()

                if !state.devJunkGroups.flatMap(\.items).isEmpty {
                    HStack(spacing: 8) {
                        Button("全选") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedDevJunkIDs = Set(state.devJunkGroups.flatMap(\.items).map(\.id))
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(NeatTheme.accent(for: .developerCleaner))

                        Text("·").foregroundStyle(.quaternary)

                        Button("清空") {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedDevJunkIDs.removeAll()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                HStack(spacing: 5) {
                    Text("已选 \(state.selectedDevJunkIDs.count) 项")
                        .foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.quaternary)
                    Text(ByteFormat.string(from: state.selectedDevJunkSize))
                        .fontWeight(.semibold)
                        .foregroundStyle(state.deletionMode == .permanentDelete ? NeatTheme.brandCoral : NeatTheme.accent(for: .developerCleaner))
                }
                .font(.subheadline.monospacedDigit())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .contentTransition(.numericText())

                Button(state.deletionMode == .permanentDelete ? "永久删除选中项" : "清理选中开发垃圾") {
                    state.requestCleanDeveloperJunk()
                }
                .buttonStyle(NeatPrimaryButtonStyle(
                    gradient: state.deletionMode == .permanentDelete ? NeatTheme.destructiveGradient : NeatTheme.gradient(for: .developerCleaner)
                ))
                .fixedSize(horizontal: true, vertical: false)
                .disabled(state.selectedDevJunkIDs.isEmpty || state.isDeleting)
            }
        }
    }
}

private struct DevJunkCategoryCard: View {
    let group: DevJunkCategoryGroup
    let isExpanded: Bool
    @Binding var selectedIDs: Set<String>
    let onToggleExpand: () -> Void
    let onExclude: (DevJunkItem) -> Void

    @State private var isHeaderHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var itemIDs: Set<String> { Set(group.items.map(\.id)) }
    private var allSelected: Bool { !itemIDs.isEmpty && itemIDs.isSubset(of: selectedIDs) }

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

                NeatCheckbox(isChecked: allSelected, accent: color, isDisabled: group.items.isEmpty) {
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
                    HStack(spacing: 6) {
                        Text(group.category.rawValue)
                            .font(.subheadline.weight(.semibold))
                        if !group.items.isEmpty {
                            NeatBadgePill(text: "\(group.items.count) 项", color: color)
                        }
                    }
                    Text(group.category.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(ByteFormat.string(from: group.totalSize))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(group.totalSize > 0 ? color : .secondary)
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

                if group.items.isEmpty {
                    Text("该分类下暂未检测到可清理项目。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                } else {
                    VStack(spacing: 2) {
                        ForEach(group.items) { item in
                            DevJunkItemRow(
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

private struct DevJunkItemRow: View {
    let item: DevJunkItem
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
                    NeatBadgePill(text: item.detail, color: accent)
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
                NeatIconActionButton(systemImage: "shield.slash", helpText: "加入排除列表", tint: NeatTheme.brandAmber, action: onExclude)
                NeatIconActionButton(systemImage: "magnifyingglass", helpText: "在访达中显示", tint: accent) {
                    RunningAppController.revealInFinder(item.url)
                }
            }
            .opacity(isHovered ? 1.0 : 0.55)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isHovered ? (colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.035)) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggle)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) { isHovered = hovering }
        }
    }
}
