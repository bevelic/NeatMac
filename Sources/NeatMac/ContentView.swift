import NeatMacCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var state: AppState
    @State private var isWindowDropTargeted = false
    @State private var isToastHovered = false
    @State private var expandedGroup: SidebarSection.Group = .apps
    @State private var hoveredGroup: SidebarSection.Group? = nil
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
            async let updateCheck: Void = state.checkForUpdates(manual: false)
            async let licenseCheck: Void = state.verifyStoredLicenseOnLaunch()
            _ = await (updateCheck, licenseCheck)
        }
        .onChange(of: state.selectedSection) { _, newSection in
            if let parent = newSection.parentGroup, expandedGroup != parent {
                withAnimation(NeatTheme.snappySpring) {
                    expandedGroup = parent
                }
            }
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
                        if state.hasProEntitlement {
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

            // Pinned Overview + Single-Expand Accordion Groups
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    // Primary-level Overview (same visual weight as top-level groups)
                    SidebarItemButton(
                        section: .overview,
                        isSelected: state.selectedSection == .overview,
                        badgeText: nil,
                        namespace: sidebarNS,
                        style: .primary
                    ) {
                        withAnimation(NeatTheme.snappySpring) {
                            state.selectedSection = .overview
                        }
                    }

                    Divider()
                        .opacity(0.28)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)

                    // Collapsible accordion groups (strictly 1 group expanded at all times)
                    // with Photo Cleaner elevated as a standalone top-level flagship entry right after Cleanup
                    ForEach(SidebarSection.Group.collapsibleGroups) { group in
                        sidebarAccordionGroup(group)

                        if group == .cleanup {
                            SidebarItemButton(
                                section: .photoCleaner,
                                isSelected: state.selectedSection == .photoCleaner,
                                badgeText: sidebarBadge(for: .photoCleaner),
                                namespace: sidebarNS,
                                style: .primary
                            ) {
                                withAnimation(NeatTheme.snappySpring) {
                                    state.selectedSection = .photoCleaner
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

            Spacer(minLength: 0)

            // Bottom Pinned Settings + Version Footer
            VStack(spacing: 8) {
                Divider()
                    .opacity(0.28)
                    .padding(.horizontal, 6)

                SidebarItemButton(
                    section: .settings,
                    isSelected: state.selectedSection == .settings,
                    badgeText: (!state.fullDiskAccessStatus.isGranted || !state.photoLibraryAuthStatus.canReadPhotos) ? "!" : nil,
                    namespace: sidebarNS,
                    style: .primary
                ) {
                    withAnimation(NeatTheme.snappySpring) {
                        state.selectedSection = .settings
                    }
                }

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
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
        .background(.ultraThinMaterial)
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func sidebarAccordionGroup(_ group: SidebarSection.Group) -> some View {
        let isExpanded = expandedGroup == group
        let hasSelectedChild = group.sections.contains(state.selectedSection)
        let summaryBadge = collapsedGroupSummary(for: group)
        let groupAccent = appearance.resolvedAccent(for: group.sections.first ?? .overview)
        let groupGradient = NeatTheme.gradient(for: group.sections.first ?? .overview)

        VStack(alignment: .leading, spacing: 4) {
            // Level-1 Group Header
            Button {
                let target = (expandedGroup == group) ? nextAccordionGroup(after: group) : group
                withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                    expandedGroup = target
                }
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .fill(
                                isExpanded
                                    ? AnyShapeStyle(groupGradient)
                                    : AnyShapeStyle(groupAccent.opacity(colorScheme == .dark ? 0.16 : 0.13))
                            )
                            .frame(width: 28, height: 28)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                    .strokeBorder(
                                        Color.white.opacity(isExpanded ? 0.28 : (colorScheme == .dark ? 0.08 : 0.35)),
                                        lineWidth: 0.75
                                    )
                            )
                            .shadow(color: isExpanded ? groupAccent.opacity(0.32) : .clear, radius: 5, y: 2)

                        Image(systemName: group.systemImage)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isExpanded ? .white : groupAccent)
                    }

                    Text(group.localizedTitle)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(
                            isExpanded
                                ? groupAccent
                                : (hasSelectedChild ? Color.primary : Color.primary.opacity(0.84))
                        )
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if !isExpanded && hasSelectedChild {
                        Circle()
                            .fill(groupAccent)
                            .frame(width: 5.5, height: 5.5)
                    }

                    Spacer(minLength: 4)

                    if !isExpanded, let summaryBadge {
                        Text(summaryBadge)
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                            )
                            .layoutPriority(1)
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(isExpanded ? groupAccent : Color.secondary.opacity(0.65))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background {
                    if hoveredGroup == group && !isExpanded {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.04))
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    hoveredGroup = hovering ? group : (hoveredGroup == group ? nil : hoveredGroup)
                }
            }

            // Level-2 Child Items (aligned with subtle vertical guide rail beneath parent icon)
            if isExpanded {
                HStack(alignment: .top, spacing: 0) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(
                            LinearGradient(
                                colors: [
                                    groupAccent.opacity(colorScheme == .dark ? 0.36 : 0.30),
                                    groupAccent.opacity(colorScheme == .dark ? 0.10 : 0.08)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 1.5)
                        .padding(.leading, 23)
                        .padding(.trailing, 11)
                        .padding(.vertical, 6)

                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(group.sections) { section in
                            SidebarItemButton(
                                section: section,
                                isSelected: state.selectedSection == section,
                                badgeText: sidebarBadge(for: section),
                                namespace: sidebarNS,
                                style: .secondary
                            ) {
                                withAnimation(NeatTheme.snappySpring) {
                                    state.selectedSection = section
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func nextAccordionGroup(after current: SidebarSection.Group) -> SidebarSection.Group {
        let groups = SidebarSection.Group.collapsibleGroups
        guard let idx = groups.firstIndex(of: current), groups.count > 1 else {
            return current
        }
        return idx + 1 < groups.count ? groups[idx + 1] : groups[idx - 1]
    }

    private func collapsedGroupSummary(for group: SidebarSection.Group) -> String? {
        switch group {
        case .apps:
            if state.totalOutdatedPackageCount > 0 {
                return "\(state.totalOutdatedPackageCount) 可更新"
            }
            return nil
        case .cleanup:
            let totalBytes = (state.hasScannedJunk ? state.totalJunkSize : 0)
                + (state.hasScannedLargeFiles ? state.totalLargeFileSize : 0)
                + (state.hasScannedDuplicates ? state.totalDuplicateReclaimableSize : 0)
                + (state.hasScannedDevJunk ? state.totalDevJunkSize : 0)
            if totalBytes > 0 {
                return ByteFormat.string(from: totalBytes)
            }
            return nil
        case .tools:
            if state.hasScannedStartupItems, !state.startupItems.isEmpty {
                return "\(state.startupItems.count)"
            }
            return nil
        case .maintenance:
            return nil
        }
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
        case .purePaste:
            if state.purePasteConfig.isEnabled {
                if let until = state.purePastePausedUntil, until > Date() {
                    return L10n.t("暂停", "Paused")
                }
                return "ON"
            }
            return nil
        case .keepAwake:
            if state.keepAwakeState.isActive {
                if let expires = state.keepAwakeState.expiresAt {
                    return AppState.formatClockTime(expires)
                }
                return "ON"
            }
            return nil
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
        case .purePaste:
            PurePasteView(state: state)
        case .keepAwake:
            KeepAwakeView(state: state)
        case .settings:
            SettingsAndPermissionsView(state: state)
        }
    }
}

private struct SidebarItemButton: View {
    enum Style {
        case primary
        case secondary
    }

    let section: SidebarSection
    let isSelected: Bool
    let badgeText: String?
    let namespace: Namespace.ID
    var style: Style = .primary
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    var body: some View {
        let accent = appearance.resolvedAccent(for: section)
        let isPrimary = (style == .primary)
        let cornerRadius: CGFloat = isPrimary ? 11 : 9

        Button(action: action) {
            HStack(spacing: isPrimary ? 10 : 8.5) {
                if isPrimary {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .fill(
                                isSelected
                                    ? AnyShapeStyle(NeatTheme.gradient(for: section))
                                    : AnyShapeStyle(accent.opacity(colorScheme == .dark ? 0.18 : 0.14))
                            )
                            .frame(width: 28, height: 28)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                    .strokeBorder(
                                        Color.white.opacity(isSelected ? 0.28 : (colorScheme == .dark ? 0.08 : 0.35)),
                                        lineWidth: 0.75
                                    )
                            )
                            .shadow(color: isSelected ? accent.opacity(0.35) : .clear, radius: 5, y: 2)

                        Image(systemName: section.systemImage)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isSelected ? .white : accent)
                    }
                } else {
                    Image(systemName: section.systemImage)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? accent : accent.opacity(colorScheme == .dark ? 0.78 : 0.85))
                        .frame(width: 18, height: 18)
                }

                Text(section.localizedTitle)
                    .font(
                        isPrimary
                            ? .system(size: 14.5, weight: .bold)
                            : .system(size: 12.5, weight: isSelected ? .semibold : .medium)
                    )
                    .foregroundStyle(
                        isPrimary
                            ? (isSelected ? accent : Color.primary.opacity(0.88))
                            : (isSelected ? Color.primary : Color.secondary)
                    )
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
            .padding(.horizontal, isPrimary ? 10 : 9)
            .padding(.vertical, isPrimary ? 7 : 6.5)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.88))
                        .neatLiquidGlass(
                            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                            tint: accent.opacity(colorScheme == .dark ? 0.08 : 0.05)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.82),
                                            accent.opacity(colorScheme == .dark ? 0.30 : 0.22)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.85
                                )
                        )
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.20 : 0.06), radius: 5, y: 2)
                        .matchedGeometryEffect(id: "sidebarActivePill", in: namespace)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.04))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}
