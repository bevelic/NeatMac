import NeatMacCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var state: AppState
    @State private var isWindowDropTargeted = false
    @State private var isToastHovered = false
    @Namespace private var sidebarNS
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    var body: some View {
        HStack(spacing: 0) {
            sidebarView
                .frame(width: 236)
                .layoutPriority(1)

            Rectangle()
                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07))
                .frame(width: 1)
                .ignoresSafeArea()

            ZStack(alignment: .top) {
                NeatCanvasBackground(accent: NeatTheme.accent(for: state.selectedSection))

                detailContent
                    .id(state.selectedSection)
                    .transition(.opacity.combined(with: .scale(scale: 0.992)))
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .animation(.easeOut(duration: 0.18), value: state.selectedSection)
            }
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay(alignment: .top) {
                if let summary = state.lastSummary {
                    DeletionSummaryBanner(
                        summary: summary,
                        onRetryWithAdmin: {
                            state.retryPermissionBlockedWithAdmin()
                        },
                        onDismiss: {
                            withAnimation(NeatTheme.snappySpring) {
                                state.lastSummary = nil
                            }
                        }
                    )
                    .padding(.top, 14)
                    .padding(.horizontal, 24)
                    .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.94)))
                } else if let status = state.statusMessage {
                    statusToast(status)
                        .padding(.top, 14)
                        .padding(.horizontal, 24)
                        .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.94)))
                }
            }
            .animation(NeatTheme.snappySpring, value: state.lastSummary != nil)
            .animation(NeatTheme.snappySpring, value: state.statusMessage)
        }
        .overlay {
            if let progress = state.deletionProgress {
                DeletionProgressOverlay(progress: progress)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if isWindowDropTargeted {
                windowDropOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(NeatTheme.snappySpring, value: isWindowDropTargeted)
        .animation(NeatTheme.snappySpring, value: state.deletionProgress != nil)
        .onDrop(of: [.fileURL], isTargeted: $isWindowDropTargeted) { providers in
            let valid = providers.filter { $0.canLoadObject(ofClass: URL.self) }
            guard !valid.isEmpty else { return false }
            for provider in valid {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        await state.handleDroppedURLs([url])
                    }
                }
            }
            return true
        }
        .alert(
            state.pendingConfirmation?.title ?? "确认永久删除",
            isPresented: Binding(
                get: { state.pendingConfirmation != nil },
                set: { shown in
                    if !shown { state.pendingConfirmation = nil }
                }
            )
        ) {
            Button("取消", role: .cancel) {
                state.pendingConfirmation = nil
            }
            Button("确认永久删除", role: .destructive) {
                state.confirmPendingDeletion()
            }
        } message: {
            Text(state.pendingConfirmation?.message ?? "")
        }
        .sheet(isPresented: $state.showUpdateSheet) {
            if let info = state.availableUpdate {
                UpdateAvailableSheetView(
                    currentVersion: state.currentAppVersion,
                    info: info,
                    phase: state.updateInstallPhase,
                    onStartDownload: { state.startUpdateDownload() },
                    onCancelDownload: { state.cancelUpdateDownload() },
                    onInstallAndRelaunch: { state.installAndRelaunchUpdate() },
                    onOpenReleasePage: { state.openReleasePage(info) },
                    onSkip: { state.skipAvailableUpdate() },
                    onClose: { state.showUpdateSheet = false }
                )
            }
        }
        .task {
            await state.checkForUpdates(manual: false)
        }
        .id(state.appLanguage)
    }

    // MARK: - Custom Translucent Sidebar

    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Brand header (clears hidden-titlebar traffic lights nicely)
            HStack(spacing: 11) {
                Image(nsImage: AppIconManager.previewImage(for: state.appIconPreset))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 36, height: 36)
                    .shadow(color: NeatTheme.brandIndigo.opacity(0.25), radius: 5, y: 2)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text("NeatMac")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                        if state.proLicenseState.isActivated {
                            NeatProBadge()
                        }
                    }
                    Text(L10n.t("原生清理与卸载", "Native Cleaner & Uninstaller"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 38)
            .padding(.bottom, 20)

            // Grouped Navigation items
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(SidebarSection.Group.allCases) { group in
                        VStack(alignment: .leading, spacing: 3) {
                            if group != .maintenance {
                                Text(group.localizedTitle)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 2)
                            }
                            ForEach(group.sections) { section in
                                SidebarItemButton(
                                    section: section,
                                    isSelected: state.selectedSection == section,
                                    badgeText: sidebarBadge(for: section),
                                    namespace: sidebarNS
                                ) {
                                    withAnimation(NeatTheme.snappySpring) {
                                        state.selectedSection = section
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

            Spacer()

            // Bottom trash monitor + safety cards
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill((state.isTrashMonitorEnabled ? NeatTheme.brandCyan : Color.secondary).opacity(0.16))
                            .frame(width: 24, height: 24)
                        Image(systemName: "trash.slash.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(state.isTrashMonitorEnabled ? NeatTheme.brandCyan : .secondary)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t("废纸篓监控", "Trash Monitor"))
                            .font(.caption.weight(.semibold))
                        Text(state.isTrashMonitorEnabled ? L10n.t("移入废纸篓自动提醒", "Alerts on app trash") : L10n.t("已暂停监控", "Paused"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Toggle("", isOn: $state.isTrashMonitorEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.035))
                )


                // Version & Update Check Pill
                if let update = state.availableUpdate {
                    Button {
                        state.showUpdateSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                            Text("发现新版本 v\(update.version)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(NeatTheme.brandGradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: NeatTheme.brandIndigo.opacity(0.32), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                } else {
                    HStack {
                        Text("v\(state.currentAppVersion)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                        Spacer()
                        Button {
                            Task { await state.checkForUpdates(manual: true) }
                        } label: {
                            HStack(spacing: 4) {
                                if state.isCheckingUpdates {
                                    ProgressView()
                                        .controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 10, weight: .medium))
                                }
                                Text(state.isCheckingUpdates ? L10n.t("检查中…", "Checking…") : L10n.t("检查更新", "Updates"))
                                    .font(.caption2.weight(.medium))
                            }
                            .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(state.isCheckingUpdates)
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 2)
                }
            }
            .padding(12)
        }
        .background(.ultraThinMaterial)
        .ignoresSafeArea()
    }

    private func sidebarBadge(for section: SidebarSection) -> String? {
        switch section {
        case .overview:
            return nil
        case .uninstaller:
            return state.installedApps.isEmpty ? nil : "\(state.installedApps.count)"
        case .packageUpdates:
            return state.totalOutdatedPackageCount > 0 ? "\(state.totalOutdatedPackageCount)" : nil
        case .leftovers:
            guard state.hasScannedLeftovers, state.totalLeftoverSize > 0 else { return nil }
            return ByteFormat.string(from: state.totalLeftoverSize)
        case .systemJunk:
            guard state.hasScannedJunk, state.totalJunkSize > 0 else { return nil }
            return ByteFormat.string(from: state.totalJunkSize)
        case .developerCleaner:
            guard state.hasScannedDevJunk, state.totalDevJunkSize > 0 else { return nil }
            return ByteFormat.string(from: state.totalDevJunkSize)
        case .largeFiles:
            guard state.hasScannedLargeFiles, state.totalLargeFileSize > 0 else { return nil }
            return ByteFormat.string(from: state.totalLargeFileSize)
        case .photoCleaner:
            guard state.hasScannedPhotos, !state.similarPhotoGroups.isEmpty else { return nil }
            return "\(state.similarPhotoGroups.count) 组"
        case .spaceExplorer:
            return nil
        case .duplicates:
            guard state.hasScannedDuplicates, state.totalDuplicateReclaimableSize > 0 else { return nil }
            return ByteFormat.string(from: state.totalDuplicateReclaimableSize)
        case .startupItems:
            guard state.hasScannedStartupItems, !state.startupItems.isEmpty else { return nil }
            return "\(state.startupItems.count)"
        case .exclusions:
            return state.exclusionEntries.isEmpty ? nil : "\(state.exclusionEntries.count)"
        case .settings:
            return nil
        }
    }

    private func statusToast(_ status: String) -> some View {
        let isSuccess = status.contains("成功") || status.contains("已完成") || status.contains("已切换") || status.contains("已保存") || status.contains("已清空")
        let tint = isSuccess ? NeatTheme.brandEmerald : NeatTheme.brandCyan
        let iconName = isSuccess ? "checkmark.circle.fill" : "info.circle.fill"

        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.22))
                    .frame(width: 24, height: 24)
                Image(systemName: iconName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(status)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            ToastCloseButton(helpText: "关闭") {
                withAnimation(NeatTheme.snappySpring) {
                    state.statusMessage = nil
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 9)
        .padding(.vertical, 8)
        .liquidGlassToast(tint: tint, maxWidth: 520, isCapsule: true)
        .onHover { hovering in
            isToastHovered = hovering
        }
        .task(id: "\(status)-\(appearance.toastDuration)") {
            let duration = appearance.toastDuration
            var elapsed: Double = 0
            while elapsed < duration {
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { return }
                if !isToastHovered {
                    elapsed += 0.2
                }
            }
            withAnimation(NeatTheme.snappySpring) {
                if state.statusMessage == status {
                    state.statusMessage = nil
                }
            }
        }
    }

    private var windowDropOverlay: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(NeatTheme.brandGradient)
                        .frame(width: 68, height: 68)
                        .shadow(color: NeatTheme.brandCyan.opacity(0.45), radius: 16)
                    Image(systemName: "arrow.down.app.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text("松开以扫描并卸载 .app")
                    .font(.title3.bold())
                Text("NeatMac 将立即解析 Bundle ID 并列出所有关联文件")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(36)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(NeatTheme.brandGradient, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            )
            .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch state.selectedSection {
        case .overview:
            OverviewView(state: state)
        case .uninstaller:
            AppUninstallerView(state: state)
        case .packageUpdates:
            PackageUpdatesView(state: state)
        case .leftovers:
            LeftoverCleanerView(state: state)
        case .systemJunk:
            SystemJunkView(state: state)
        case .developerCleaner:
            DeveloperCleanerView(state: state)
        case .largeFiles:
            LargeFilesView(state: state)
        case .photoCleaner:
            PhotoCleanerView(state: state)
        case .spaceExplorer:
            SpaceExplorerView(state: state)
        case .duplicates:
            DuplicateFilesView(state: state)
        case .startupItems:
            StartupItemsView(state: state)
        case .exclusions:
            ExclusionListView(state: state)
        case .settings:
            SettingsAndPermissionsView(state: state)
        }
    }
}

private struct SidebarItemButton: View {
    let section: SidebarSection
    let isSelected: Bool
    let badgeText: String?
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    var body: some View {
        let accent = appearance.resolvedAccent(for: section)

        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .fill(isSelected ? AnyShapeStyle(NeatTheme.gradient(for: section)) : AnyShapeStyle(accent.opacity(0.14)))
                        .frame(width: 26, height: 26)
                        .shadow(color: isSelected ? accent.opacity(0.35) : .clear, radius: 4, y: 2)

                    Image(systemName: section.systemImage)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : accent)
                }

                Text(section.localizedTitle)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                if let badgeText {
                    Text(badgeText)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isSelected ? accent.opacity(0.18) : Color.primary.opacity(0.07))
                        )
                        .foregroundStyle(isSelected ? accent : .secondary)
                        .contentTransition(.numericText())
                        .layoutPriority(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.88))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.80),
                                            accent.opacity(0.30)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 1
                                )
                        )
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.06), radius: 6, y: 2)
                        .matchedGeometryEffect(id: "sidebarActivePill", in: namespace)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.04))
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
