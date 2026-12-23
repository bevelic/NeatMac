import NeatMacCore
import SwiftUI

struct PackageUpdatesView: View {
    @Bindable var state: AppState
    @State private var searchQuery = ""
    @State private var showIgnoredSheet = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    private let accent = NeatTheme.accent(for: .packageUpdates)
    private let gradient = NeatTheme.gradient(for: .packageUpdates)

    private var filteredUpdates: [PackageUpdateItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return state.visiblePackageUpdates.filter { item in
            if q.isEmpty { return true }
            return item.name.lowercased().contains(q)
                || item.ecosystem.title.lowercased().contains(q)
                || item.kindLabel.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(gradient)
                        .frame(width: 40, height: 40)
                        .shadow(color: accent.opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("应用更新", "App Updates"))
                        .font(.title3.bold())
                        .lineLimit(1)
                    Text("自动识别 Homebrew、npm、pnpm、Yarn、Bun、pip、uv、Poetry、Conda、Cargo、RubyGems 可用更新。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button {
                        showIgnoredSheet = true
                    } label: {
                        let count = state.ignoredPackageUpdates.count
                        Label(count > 0 ? "已忽略 (\(count))…" : "已忽略…", systemImage: "eye.slash")
                            .lineLimit(1)
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)

                    if !filteredUpdates.isEmpty {
                        Button {
                            Task { await state.upgradeAllVisiblePackages() }
                        } label: {
                            HStack(spacing: 6) {
                                Label(
                                    state.isUpgradingAllPackages ? "正在批量更新…" : "一键更新 (\(filteredUpdates.count))",
                                    systemImage: "arrow.down.circle.fill"
                                )
                                .lineLimit(1)
                                NeatProBadge(inverted: true)
                            }
                        }
                        .buttonStyle(NeatPrimaryButtonStyle(gradient: LinearGradient(
                            colors: [NeatTheme.brandEmerald, NeatTheme.brandCyan],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )))
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(state.isUpgradingAllPackages || state.isScanningPackageUpdates)
                    }

                    Button {
                        Task { await state.scanPackageUpdates() }
                    } label: {
                        Label(state.hasScannedPackageUpdates ? "重新检查" : "检查更新", systemImage: "magnifyingglass")
                            .lineLimit(1)
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(gradient: gradient))
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(state.isScanningPackageUpdates || state.isUpgradingAllPackages)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 10)

            // Bar 1: Search bar
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("搜索包名、应用名或生态", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(appearance.theme.inputFillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1)
            )
            .padding(.horizontal, 18)
            .padding(.bottom, 10)

            // Bar 2: Installed ecosystems quick pills (left) + Fixed-width ecosystem dropdown (far right)
            HStack(spacing: 10) {
                if !state.installedEcosystems.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ecosystemChip(title: "全部", count: state.totalOutdatedPackageCount, isSelected: state.selectedPackageEcosystem == nil) {
                                withAnimation(NeatTheme.snappySpring) {
                                    state.selectedPackageEcosystem = nil
                                }
                            }

                            ForEach(PackageEcosystem.allCases.filter { state.installedEcosystems[$0] != nil }) { eco in
                                let count = state.packageScanResults[eco]?.items.filter { !state.ignoredPackageUpdateStore.isIgnored($0) }.count ?? 0
                                ecosystemChip(title: eco.title, count: count, icon: eco.systemImage, isSelected: state.selectedPackageEcosystem == eco) {
                                    withAnimation(NeatTheme.snappySpring) {
                                        state.selectedPackageEcosystem = (state.selectedPackageEcosystem == eco) ? nil : eco
                                    }
                                }
                            }
                        }
                    }
                } else {
                    Text("支持 Homebrew、npm、pnpm、Yarn、Bun、pip、uv、Poetry、Conda、Cargo、RubyGems")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }

                let selectedEcoTitle: String = {
                    if let eco = state.selectedPackageEcosystem {
                        let count = state.packageScanResults[eco]?.items.filter { !state.ignoredPackageUpdateStore.isIgnored($0) }.count ?? 0
                        return count > 0 ? "\(eco.title) (\(count))" : eco.title
                    }
                    let installedCount = state.installedEcosystems.count
                    return installedCount > 0 ? "全部生态 (\(installedCount))" : "全部生态"
                }()

                NeatDropdownButton(
                    title: selectedEcoTitle,
                    icon: state.selectedPackageEcosystem?.systemImage ?? "shippingbox.fill",
                    iconTint: accent,
                    expandToFill: true
                ) {
                    Button {
                        withAnimation(NeatTheme.snappySpring) {
                            state.selectedPackageEcosystem = nil
                        }
                    } label: {
                        let isAll = state.selectedPackageEcosystem == nil
                        Label(
                            isAll ? "全部已安装生态 (\(state.installedEcosystems.count)) · 当前" : "全部已安装生态 (\(state.installedEcosystems.count))",
                            systemImage: "square.grid.2x2.fill"
                        )
                    }

                    Divider()

                    ForEach(PackageEcosystem.allCases) { eco in
                        let installed = state.installedEcosystems[eco] != nil
                        let count = state.packageScanResults[eco]?.items.filter { !state.ignoredPackageUpdateStore.isIgnored($0) }.count ?? 0
                        let suffix = installed ? (count > 0 ? " · \(count) 项更新" : "") : "（未安装）"
                        let isCurrent = state.selectedPackageEcosystem == eco
                        Button {
                            withAnimation(NeatTheme.snappySpring) {
                                state.selectedPackageEcosystem = eco
                            }
                            if state.hasScannedPackageUpdates, state.packageScanResults[eco] == nil {
                                Task { await state.scanPackageUpdates(ecosystem: eco) }
                            }
                        } label: {
                            Label(
                                isCurrent ? "\(eco.title)\(suffix) · 当前" : "\(eco.title)\(suffix)",
                                systemImage: eco.systemImage
                            )
                        }
                    }
                }
                .frame(width: 164)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)

            // Batch upgrade live progress banner
            if state.isUpgradingAllPackages && state.batchUpgradeTotal > 0 {
                let fraction = Double(state.batchUpgradeCompleted) / Double(max(1, state.batchUpgradeTotal))
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("正在批量更新：\(state.batchUpgradeCurrentName)")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text("已完成 \(state.batchUpgradeCompleted) / \(state.batchUpgradeTotal) · 成功 \(state.batchUpgradeSucceeded) · 失败 \(state.batchUpgradeFailed)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("停止更新") {
                            state.cancelBatchPackageUpgrade()
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.08))
                            Capsule()
                                .fill(NeatTheme.gradient(for: .packageUpdates))
                                .frame(width: max(8, geo.size.width * CGFloat(fraction)))
                                .animation(.easeOut(duration: 0.25), value: fraction)
                        }
                    }
                    .frame(height: 6)
                }
                .padding(12)
                .neatCard(cornerRadius: 12, isHighlighted: true, accent: accent)
                .padding(.horizontal, 18)
                .padding(.bottom, 10)
            }

            // Main body
            if state.isScanningPackageUpdates {
                let targetTitle = state.selectedPackageEcosystem?.title ?? "全部已安装生态"
                ScanningRadarView(
                    title: "正在检查可用更新",
                    subtitle: "正在并发查询 \(targetTitle) 的最新版本信息…",
                    accent: accent,
                    symbol: "arrow.triangle.2.circlepath.circle.fill"
                )
            } else if !state.hasScannedPackageUpdates {
                NeatEmptyStateView(
                    icon: "arrow.triangle.2.circlepath.circle.fill",
                    title: "统一检查本机应用与开发包更新",
                    subtitle: "本机已检测到 \(state.installedEcosystems.count) 个可用包管理生态。可在上方下拉选择单个类型或全部检查，支持一键更新、逐个更新与忽略更新。",
                    accent: accent,
                    actionTitle: "立即检查更新"
                ) {
                    Task { await state.scanPackageUpdates() }
                }
            } else if let selected = state.selectedPackageEcosystem, state.installedEcosystems[selected] == nil {
                NeatEmptyStateView(
                    icon: selected.systemImage,
                    title: "未检测到 \(selected.title)",
                    subtitle: "当前系统 PATH 中未找到 \(selected.binaryNames.joined(separator: " / "))，请切换其他生态类型。",
                    accent: .secondary
                )
            } else if filteredUpdates.isEmpty {
                NeatEmptyStateView(
                    icon: "checkmark.seal.fill",
                    title: "所有应用与包均为最新",
                    subtitle: searchQuery.isEmpty
                        ? "当前所选生态下没有待更新项目。"
                        : "没有匹配「\(searchQuery)」的更新项目。",
                    accent: NeatTheme.brandEmerald
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredUpdates) { item in
                            PackageUpdateRowCard(
                                item: item,
                                isUpdating: state.updatingPackageIDs.contains(item.id),
                                errorMessage: state.packageUpgradeErrors[item.id],
                                onUpgrade: {
                                    Task { await state.upgradeSinglePackage(item) }
                                },
                                onIgnore: {
                                    withAnimation(NeatTheme.snappySpring) {
                                        state.ignorePackageUpdate(item)
                                    }
                                },
                                onCleanupOrphanCask: {
                                    Task { await state.cleanupOrphanCaskRecord(item) }
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 20)
                }
            }
        }
        .task {
            if state.installedEcosystems.isEmpty {
                await state.detectInstalledPackageEcosystems()
            }
        }
        .sheet(isPresented: $showIgnoredSheet) {
            IgnoredPackageUpdatesSheet(state: state)
        }
    }

    private func ecosystemChip(
        title: String,
        count: Int,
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
                    .lineLimit(1)
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(isSelected ? Color.white.opacity(0.24) : accent.opacity(0.16)))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                Capsule().fill(isSelected ? AnyShapeStyle(accent) : AnyShapeStyle(colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.85)))
            )
            .overlay(
                Capsule().strokeBorder(isSelected ? accent : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct PackageUpdateRowCard: View {
    let item: PackageUpdateItem
    let isUpdating: Bool
    let errorMessage: String?
    let onUpgrade: () -> Void
    let onIgnore: () -> Void
    let onCleanupOrphanCask: () -> Void

    @State private var isHovered = false

    private var isOrphanCaskError: Bool {
        guard item.ecosystem == .homebrew && item.isCask, let err = errorMessage?.lowercased() else {
            return false
        }
        return err.contains("is not there")
    }

    private var isBrokenPkgReceiptError: Bool {
        guard item.ecosystem == .homebrew && item.isCask, let err = errorMessage?.lowercased() else {
            return false
        }
        return err.contains("install-location")
    }

    private var isSystemManagedPipError: Bool {
        guard item.ecosystem == .pip, let err = errorMessage?.lowercased() else {
            return false
        }
        return err.contains("uninstall-no-record-file") || err.contains("externally-managed-environment")
    }

    private func formattedErrorText(_ raw: String) -> String {
        if isOrphanCaskError {
            return "应用本体已不存在（可能之前已卸载，但 Homebrew 仍残留记录）：\(raw)"
        }
        if isBrokenPkgReceiptError {
            return "系统安装包收据损坏（应用本体仍在），可在终端执行 sudo pkgutil --forget <包ID> 后重试：\(raw)"
        }
        if isSystemManagedPipError {
            return "该包由 Homebrew 或系统托管，无法直接用 pip 升级，建议点击「忽略」：\(raw)"
        }
        return raw
    }

    var body: some View {
        let color = NeatTheme.accent(for: .packageUpdates)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(color.opacity(0.14))
                        .frame(width: 34, height: 34)
                    Image(systemName: item.ecosystem.systemImage)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(color)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(item.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        NeatBadgePill(text: item.kindLabel, color: color)
                        NeatBadgePill(text: item.ecosystem.categoryLabel, color: .secondary)
                    }

                    HStack(spacing: 6) {
                        Text(item.currentVersion)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                        Text(item.latestVersion)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(NeatTheme.brandEmerald)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    onIgnore()
                } label: {
                    Label("忽略", systemImage: "eye.slash")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
                .buttonStyle(NeatSecondaryButtonStyle())
                .fixedSize(horizontal: true, vertical: false)
                .disabled(isUpdating)

                Button {
                    onUpgrade()
                } label: {
                    HStack(spacing: 5) {
                        if isUpdating {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                        } else {
                            Image(systemName: "arrow.down.circle.fill")
                        }
                        Text(isUpdating ? "更新中…" : "更新")
                            .lineLimit(1)
                    }
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .packageUpdates)))
                .fixedSize(horizontal: true, vertical: false)
                .disabled(isUpdating)
            }

            if let errorMessage, !errorMessage.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(NeatTheme.brandAmber)
                    Text(formattedErrorText(errorMessage))
                        .font(.caption2)
                        .foregroundStyle(NeatTheme.brandAmber)
                        .lineLimit(2)
                    if isOrphanCaskError {
                        Spacer(minLength: 4)
                        Button("清理残留记录") {
                            onCleanupOrphanCask()
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                        .controlSize(.mini)
                        .disabled(isUpdating)
                    }
                }
                .padding(.leading, 46)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .neatCard(cornerRadius: 12, isHighlighted: isHovered || isUpdating, accent: color)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) { isHovered = hovering }
        }
    }
}

private struct IgnoredPackageUpdatesSheet: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("已忽略的包更新")
                        .font(.title3.bold())
                    Text("这些项目在检查更新时将被自动跳过，点击「恢复提示」可重新接收更新。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                NeatIconActionButton(systemImage: "xmark", helpText: "关闭", tint: .primary) {
                    dismiss()
                }
            }

            Divider().opacity(0.5)

            if state.ignoredPackageUpdates.isEmpty {
                NeatEmptyStateView(
                    icon: "eye.slash",
                    title: "暂无已忽略更新",
                    subtitle: "在更新列表中点击「忽略」即可暂时屏蔽某个包的升级提醒。",
                    accent: NeatTheme.accent(for: .packageUpdates)
                )
                .frame(height: 220)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(state.ignoredPackageUpdates) { entry in
                            HStack(spacing: 10) {
                                Image(systemName: entry.ecosystem.systemImage)
                                    .foregroundStyle(NeatTheme.accent(for: .packageUpdates))
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(entry.name)
                                            .font(.subheadline.weight(.medium))
                                        NeatBadgePill(text: entry.ecosystem.title, color: .secondary)
                                    }
                                    Text("忽略版本：\(entry.ignoredVersion)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("恢复提示") {
                                    withAnimation(NeatTheme.snappySpring) {
                                        state.restoreIgnoredPackageUpdate(id: entry.id)
                                    }
                                }
                                .buttonStyle(NeatSecondaryButtonStyle())
                            }
                            .padding(10)
                            .neatCard(cornerRadius: 10)
                        }
                    }
                }
                .frame(height: 260)
            }

            HStack {
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .packageUpdates)))
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}
