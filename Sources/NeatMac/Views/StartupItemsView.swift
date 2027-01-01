import NeatMacCore
import SwiftUI

struct StartupItemsView: View {
    @Bindable var state: AppState
    @Environment(\.neatAppearance) private var appearance
    @State private var scopeFilter: StartupItemScope? = nil
    @State private var searchQuery = ""

    private let accent = NeatTheme.accent(for: .startupItems)
    private let gradient = NeatTheme.gradient(for: .startupItems)

    private var scopeOptions: [NeatSegmentedOption<StartupItemScope?>] {
        [NeatSegmentedOption(value: nil, title: L10n.t("全部来源", "All Scopes"))]
            + StartupItemScope.allCases.map { NeatSegmentedOption(value: Optional($0), title: $0.shortTitle) }
    }

    private var filteredItems: [StartupItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return state.startupItems.filter { item in
            if let scopeFilter, item.scope != scopeFilter { return false }
            if q.isEmpty { return true }
            return item.displayName.lowercased().contains(q)
                || item.label.lowercased().contains(q)
                || (item.executablePath?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(gradient)
                        .frame(width: 42, height: 42)
                        .shadow(color: accent.opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "bolt.badge.clock.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("启动项与后台驻留管理", "Startup Items & Background Agents"))
                        .font(.title2.bold())
                    Text(L10n.t("管理用户级启动项与后台驻留进程，按需禁用开机自启或清理失效配置。", "Manage user LaunchAgents and inspect background daemons, disable unwanted agents or remove orphaned plists."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.hasScannedStartupItems {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(state.startupItems.count)")
                            .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(gradient)
                        Text(L10n.t("个启动/后台项", "startup items"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }

                Button {
                    Task { await state.scanStartupItems() }
                } label: {
                    Label(
                        state.hasScannedStartupItems ? L10n.t("重新扫描", "Rescan") : L10n.t("扫描启动项", "Scan Items"),
                        systemImage: "arrow.clockwise"
                    )
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: gradient))
                .disabled(state.isScanningStartupItems)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            // Filter bar
            HStack(spacing: 10) {
                NeatSegmentedControl(
                    options: scopeOptions,
                    selection: $scopeFilter,
                    compact: false
                )

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField(L10n.t("搜索名称或 Label…", "Search name or label…"), text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                }
                .padding(.horizontal, 10)
                .frame(width: 220, height: 32)
                .background(appearance.theme.inputFillColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1)
                )
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            if state.isScanningStartupItems {
                ScanningRadarView(
                    title: L10n.t("正在扫描启动项与后台任务", "Scanning Login Items & Background Tasks"),
                    subtitle: L10n.t("正在解析 ~/Library/LaunchAgents 与 /Library/LaunchDaemons…", "Parsing plist entries in LaunchAgents & LaunchDaemons…"),
                    accent: accent,
                    symbol: "bolt.badge.clock.fill"
                )
            } else if !state.hasScannedStartupItems {
                NeatEmptyStateView(
                    icon: "bolt.badge.clock.fill",
                    title: L10n.t("查看并管理开机启动与后台代理", "Inspect & Manage Startup Agents"),
                    subtitle: L10n.t("识别开机自启与常驻后台的第三方代理，自动标记已卸载应用的失效启动项。系统级 Apple 项目受只读保护。", "Identify third-party login agents and orphaned plists. Apple system services are protected."),
                    accent: accent,
                    actionTitle: L10n.t("立即扫描启动项", "Scan Startup Items")
                ) {
                    Task { await state.scanStartupItems() }
                }
            } else if filteredItems.isEmpty {
                NeatEmptyStateView(
                    icon: "checkmark.seal.fill",
                    title: L10n.t("没有匹配的启动项", "No Matching Startup Items"),
                    subtitle: L10n.t("当前筛选条件下未找到 LaunchAgents 或 LaunchDaemons。", "No LaunchAgents or LaunchDaemons match the current filter."),
                    accent: NeatTheme.brandEmerald
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredItems) { item in
                            startupItemRow(item)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
        }
        .task {
            if !state.hasScannedStartupItems {
                await state.scanStartupItems()
            }
        }
    }

    private func startupItemRow(_ item: StartupItem) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill((item.isEnabled ? accent : Color.secondary).opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: item.isAppleProtected ? "lock.shield.fill" : (item.isOrphaned ? "exclamationmark.triangle.fill" : "bolt.fill"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(item.isAppleProtected ? NeatTheme.brandEmerald : (item.isOrphaned ? NeatTheme.brandCoral : (item.isEnabled ? accent : .secondary)))
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    NeatBadgePill(text: item.scope.shortTitle, color: item.scope.isUserEditable ? NeatTheme.brandCyan : NeatTheme.brandViolet)
                    if item.runAtLoad {
                        NeatBadgePill(text: L10n.t("开机运行", "RunAtLoad"), color: accent)
                    }
                    if item.keepAlive {
                        NeatBadgePill(text: L10n.t("常驻守护", "KeepAlive"), color: NeatTheme.brandRose)
                    }
                    if item.isOrphaned {
                        NeatBadgePill(text: L10n.t("程序已缺失", "Orphaned"), color: NeatTheme.brandCoral)
                    }
                    if item.isAppleProtected {
                        NeatBadgePill(text: "Apple", color: NeatTheme.brandEmerald)
                    }
                }

                Text(item.label)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let exec = item.executablePath {
                    Text(exec)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer()

            if item.scope.isUserEditable && !item.isAppleProtected {
                Toggle("", isOn: Binding(
                    get: { item.isEnabled },
                    set: { newVal in
                        Task { await state.toggleStartupItem(item, enabled: newVal) }
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help(L10n.t("启用或禁用此用户启动代理", "Enable or disable this user LaunchAgent"))
            } else {
                Text(item.isEnabled ? L10n.t("已启用", "Enabled") : L10n.t("已禁用", "Disabled"))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            }

            NeatIconActionButton(systemImage: "magnifyingglass", helpText: L10n.t("在访达中显示 plist", "Reveal plist in Finder"), tint: .secondary) {
                RunningAppController.revealInFinder(item.plistURL)
            }

            if !item.isAppleProtected {
                NeatIconActionButton(systemImage: "trash", helpText: L10n.t("移除此启动项 plist", "Remove startup plist"), tint: NeatTheme.brandCoral) {
                    state.requestDeleteStartupItem(item)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .neatCard(cornerRadius: 13)
    }
}
