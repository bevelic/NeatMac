import AppKit
import AVKit
import NeatMacCore
import SwiftUI

private struct PhotoLightboxSession: Identifiable {
    let id = UUID()
    let photos: [PhotoItem]
    let initialPhotoID: String
    let group: SimilarPhotoGroup?
}

private struct PhotoMultiCompareSession: Identifiable {
    let id = UUID()
    let group: SimilarPhotoGroup
    let initialPhotoIDs: [String]
}

struct PhotoCleanerView: View {
    @Bindable var state: AppState
    @State private var lightboxSession: PhotoLightboxSession?
    @State private var multiCompareSession: PhotoMultiCompareSession?
    @State private var compareSelectedIDs: [String] = []
    @State private var filterUnanalyzedOnly = false
    @State private var isErrorBannerHovered = false
    @State private var expandedIgnoredGroupIDs: Set<String> = []
    @State private var inspectingIgnoredID: String?
    @Environment(\.neatAppearance) private var appearance

    private let accent = NeatTheme.accent(for: .photoCleaner)
    private let gradient = NeatTheme.gradient(for: .photoCleaner)

    private var folderTitle: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if state.photoLocalFolderURL.standardizedFileURL.path == home { return "个人目录 (~)" }
        return state.photoLocalFolderURL.lastPathComponent
    }

    private var displayedGroups: [SimilarPhotoGroup] {
        if filterUnanalyzedOnly {
            return state.similarPhotoGroups.filter { $0.aiResult == nil }
        }
        return state.similarPhotoGroups
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            controlsBar

            if state.isAnalyzingPhotosWithAI, let progress = state.photoScanProgress {
                aiProgressBanner(progress)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }

            mainBody

            bottomDock
        }
        .overlay(alignment: .top) {
            if let err = state.photoErrorMessage {
                errorBanner(err)
                    .padding(.top, 14)
                    .padding(.horizontal, 24)
                    .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.94)))
            }
        }
        .animation(NeatTheme.snappySpring, value: state.photoErrorMessage)
        .sheet(isPresented: $state.showPhotoAISettingsSheet) {
            PhotoAISettingsSheet(state: state)
        }
        .sheet(item: $lightboxSession) { session in
            PhotoLightboxSheet(
                photos: session.photos,
                initialPhotoID: session.initialPhotoID,
                group: session.group,
                loader: state.photoCleanerEngine.imageLoader,
                selectedDeletionIDs: state.selectedPhotoIDsForDeletion,
                onToggleDeletion: { id in
                    togglePhotoSelection(id)
                },
                onKeepOnlyThis: { id in
                    if let group = session.group {
                        state.keepOnlyPhoto(id, in: group)
                    } else {
                        state.selectedPhotoIDsForDeletion.remove(id)
                    }
                }
            )
        }
        .sheet(item: $multiCompareSession) { session in
            PhotoMultiCompareSheet(
                group: session.group,
                initialPhotoIDs: session.initialPhotoIDs,
                loader: state.photoCleanerEngine.imageLoader,
                selectedDeletionIDs: state.selectedPhotoIDsForDeletion,
                onToggleDeletion: { id in togglePhotoSelection(id) },
                onKeepOnly: { id in state.keepOnlyPhoto(id, in: session.group) }
            )
        }
        .sheet(item: Binding(
            get: { inspectingIgnoredID.map { IgnoredPreviewToken(id: $0) } },
            set: { inspectingIgnoredID = $0?.id }
        )) { token in
            IgnoredPhotoPreviewSheet(
                photoID: token.id,
                loader: state.photoCleanerEngine.imageLoader
            )
        }
        .onChange(of: state.selectedPhotoGroupID) { _, _ in
            compareSelectedIDs = []
        }
        .alert(
            L10n.t("AI 选片用量预估确认", "AI Selection Usage Estimate"),
            isPresented: $state.showAIBatchEstimateAlert
        ) {
            Button(L10n.t("取消", "Cancel"), role: .cancel) {
                state.pendingAIBatchEstimate = nil
            }
            Button(L10n.t("开始 AI 选片", "Start AI Selection")) {
                let force = state.pendingAIBatchForceReanalyze
                state.pendingAIBatchEstimate = nil
                Task { await state.analyzeAllPhotoGroupsWithAI(forceReanalyze: force) }
            }
        } message: {
            if let est = state.pendingAIBatchEstimate {
                Text(L10n.t(
                    "共 \(est.totalGroups) 组相似照片（已命中缓存 \(est.cachedGroups) 组，本次需调用大模型 \(est.pendingGroups) 组 / \(est.pendingPhotoCount) 张，发送档位：\(est.resolutionLabel)）。\n预计上传预览图约 \(ByteFormat.string(from: est.estimatedPayloadBytes))，预估输入约 \(est.estimatedPromptTokens) Tokens（实际以服务商账单为准，本地 Ollama 为 0 费用）。",
                    "\(est.totalGroups) groups total (\(est.cachedGroups) cached, \(est.pendingGroups) groups / \(est.pendingPhotoCount) photos to analyze at \(est.resolutionLabel)).\nEstimated payload ~\(ByteFormat.string(from: est.estimatedPayloadBytes)), ~\(est.estimatedPromptTokens) prompt tokens (local Ollama is free)."
                ))
            }
        }
        .alert(
            L10n.t("移至系统照片「最近删除」", "Move to Photos Recently Deleted"),
            isPresented: $state.showPhotoLibraryDeleteConfirm
        ) {
            Button(L10n.t("取消", "Cancel"), role: .cancel) {
                state.pendingPhotoLibraryDeletionIDs = []
            }
            Button(L10n.t("确认移至最近删除", "Move to Recently Deleted"), role: .destructive) {
                Task { await state.confirmPhotoLibraryDeletion() }
            }
        } message: {
            Text(L10n.t(
                "即将把 \(state.pendingPhotoLibraryDeletionIDs.count) 项（约 \(ByteFormat.string(from: state.selectedPhotoDeletionSize))）移至 Apple 照片「最近删除」。照片会保留 30 天并同步至 iCloud，期间随时可恢复。",
                "Moving \(state.pendingPhotoLibraryDeletionIDs.count) item(s) (~\(ByteFormat.string(from: state.selectedPhotoDeletionSize))) to Photos Recently Deleted (recoverable for 30 days & synced to iCloud)."
            ))
        }
        .task(id: state.photoSourceType) {
            state.refreshPhotoLibraryAuthStatus()
            guard state.photoSourceType == .photoLibrary else { return }
            if state.photoLibraryAuthStatus == .notDetermined {
                await state.requestPhotoLibraryPermission()
            }
            if state.photoLibraryAuthStatus.canReadPhotos && state.photoAlbums.isEmpty {
                await state.loadPhotoAlbums()
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(gradient)
                    .frame(width: 40, height: 40)
                    .shadow(color: accent.opacity(0.32), radius: 8, y: 3)
                Image(systemName: "photo.stack.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("AI 智能照片清理")
                    .font(.title3.bold())
                    .lineLimit(1)
                if state.hasScannedPhotos {
                    let tokenSuffix = state.totalSessionAITokensUsed > 0
                        ? " · \(state.totalSessionAITokensUsed) tok"
                        : ""
                    Text("可省 \(ByteFormat.string(from: state.totalPhotoReclaimableSize)) · 共 \(state.totalScannedPhotoCount) 项 · \(state.similarPhotoGroups.count) 组相似 · AI 已析 \(state.analyzedPhotoGroupCount) 组\(tokenSuffix)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text("本地分组相似照片，可选用视觉模型挑出最佳一张。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                let activeName = state.activePhotoAIProfile?.name ?? L10n.t("未配置", "Not Set")
                NeatDropdownButton(
                    title: L10n.t("识图模型（\(activeName)）", "Vision Model (\(activeName))"),
                    icon: "sparkles.rectangle.stack",
                    iconTint: accent,
                    maxTitleWidth: 280,
                    showProBadge: true,
                    helpText: L10n.t("切换已配置的识图模型或打开模型设置", "Switch configured vision models or open settings")
                ) {
                    if state.photoAIProfiles.isEmpty {
                        Text(L10n.t("尚未配置识图模型", "No vision models configured"))
                            .foregroundStyle(.secondary)
                    } else {
                        Section(L10n.t("切换已配置模型", "Switch Configured Model")) {
                            ForEach(state.photoAIProfiles) { profile in
                                let isActive = profile.id == state.activePhotoAIProfile?.id
                                Button {
                                    guard state.requireProEntitlement(featureName: L10n.t("AI 智能选片", "AI Photo Selection")) else { return }
                                    state.setActivePhotoAIProfile(profile.id)
                                    state.statusMessage = "已切换识图模型为「\(profile.name)」"
                                } label: {
                                    Label(
                                        "\(profile.name) · \(profile.model)",
                                        systemImage: isActive ? "circle.inset.filled" : "circle"
                                    )
                                }
                            }
                        }
                    }

                    Divider()

                    Button {
                        guard state.requireProEntitlement(featureName: L10n.t("AI 智能选片", "AI Photo Selection")) else { return }
                        state.showPhotoAISettingsSheet = true
                    } label: {
                        Label(L10n.t("配置模型…", "Configure Models…"), systemImage: "slider.horizontal.3")
                    }
                }

                if !state.similarPhotoGroups.isEmpty {
                    Button {
                        state.prepareAIBatchAnalysis(forceReanalyze: false)
                    } label: {
                        HStack(spacing: 5) {
                            Label(
                                state.isAnalyzingPhotosWithAI ? L10n.t("AI 分析中…", "Analyzing…") : L10n.t("AI 挑最佳", "AI Pick"),
                                systemImage: "sparkles"
                            )
                            .lineLimit(1)
                            NeatProBadge(inverted: true)
                        }
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.brandGradient))
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(state.isAnalyzingPhotosWithAI || state.isScanningPhotos)
                }

                Button {
                    Task { await state.scanSimilarPhotos() }
                } label: {
                    Label(state.hasScannedPhotos ? "重新扫描" : "开始扫描", systemImage: "magnifyingglass")
                        .lineLimit(1)
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: gradient))
                .fixedSize(horizontal: true, vertical: false)
                .disabled(state.isScanningPhotos || state.isAnalyzingPhotosWithAI)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    // MARK: - Controls Bar

    private var controlsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .center, spacing: 8) {
                // Source Switcher (Liquid Glass Segmented Control)
                NeatSegmentedControl(
                    options: PhotoSourceType.allCases.map {
                        NeatSegmentedOption(value: $0, title: $0.shortTitle, icon: $0.systemImage)
                    },
                    selection: $state.photoSourceType,
                    compact: true
                )
                .disabled(state.isScanningPhotos || state.isAnalyzingPhotosWithAI)

                if state.photoSourceType == .localFolder {
                    QuickFolderMenuButton(
                        currentURL: state.photoLocalFolderURL,
                        accent: accent,
                        compact: true,
                        panelTitle: "选择要扫描相似照片的文件夹"
                    ) { url in
                        state.photoLocalFolderURL = url
                    }
                    .disabled(state.isScanningPhotos)
                } else {
                    let currentAlbumTitle: String = {
                        if let id = state.photoScanOptions.albumIdentifier,
                           let album = state.photoAlbums.first(where: { $0.id == id }) {
                            return "\(album.title) (\(album.assetCount))"
                        }
                        return L10n.t("全部照片", "All Photos")
                    }()
                    NeatDropdownButton(
                        title: currentAlbumTitle,
                        icon: "photo.on.rectangle",
                        iconTint: accent,
                        compact: true,
                        maxTitleWidth: 150
                    ) {
                        Button {
                            state.photoScanOptions.albumIdentifier = nil
                        } label: {
                            Label(
                                L10n.t("全部照片", "All Photos"),
                                systemImage: state.photoScanOptions.albumIdentifier == nil ? "circle.inset.filled" : "circle"
                            )
                        }
                        if !state.photoAlbums.isEmpty {
                            Divider()
                            ForEach(state.photoAlbums) { album in
                                Button {
                                    state.photoScanOptions.albumIdentifier = album.id
                                } label: {
                                    Label(
                                        "\(album.title) (\(album.assetCount))",
                                        systemImage: state.photoScanOptions.albumIdentifier == album.id ? "circle.inset.filled" : "circle"
                                    )
                                }
                            }
                        }
                    }
                    .disabled(state.isScanningPhotos)
                }

                NeatDropdownButton(
                    title: state.photoScanOptions.dateRange.title,
                    icon: "calendar",
                    iconTint: .secondary,
                    compact: true
                ) {
                    ForEach(PhotoDateRangeFilter.allCases) { range in
                        Button {
                            state.photoScanOptions.dateRange = range
                        } label: {
                            Label(
                                range.title,
                                systemImage: state.photoScanOptions.dateRange == range ? "circle.inset.filled" : "circle"
                            )
                        }
                    }
                }
                .disabled(state.isScanningPhotos)

                NeatDropdownButton(
                    title: "\(L10n.t("相似度：", "Sim: "))\(state.photoScanOptions.similarityPreset.shortTitle)",
                    icon: "slider.horizontal.3",
                    iconTint: .secondary,
                    compact: true
                ) {
                    ForEach(PhotoSimilarityPreset.allCases) { preset in
                        Button {
                            state.photoScanOptions.similarityPreset = preset
                        } label: {
                            Label(
                                "\(L10n.t("相似度：", "Sim: "))\(preset.shortTitle)",
                                systemImage: state.photoScanOptions.similarityPreset == preset ? "circle.inset.filled" : "circle"
                            )
                        }
                    }
                }
                .disabled(state.isScanningPhotos)

                NeatDropdownButton(
                    title: state.photoScanOptions.timeWindow.title,
                    icon: "clock",
                    iconTint: .secondary,
                    compact: true
                ) {
                    ForEach(PhotoTimeWindowOption.allCases) { window in
                        Button {
                            state.photoScanOptions.timeWindow = window
                        } label: {
                            Label(
                                window.title,
                                systemImage: state.photoScanOptions.timeWindow == window ? "circle.inset.filled" : "circle"
                            )
                        }
                    }
                }
                .disabled(state.isScanningPhotos)

                Rectangle()
                    .fill(Color.primary.opacity(0.10))
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 2)

                if !state.similarPhotoGroups.isEmpty {
                    Toggle(L10n.t("仅未析", "Unanalyzed"), isOn: $filterUnanalyzedOnly)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                        .fixedSize(horizontal: true, vertical: false)

                    NeatDropdownButton(
                        title: L10n.t("智能勾选", "Smart Select"),
                        icon: "wand.and.stars",
                        iconTint: accent,
                        compact: true
                    ) {
                        Button(L10n.t("按 AI 推荐勾选其余待删照片", "Select non-best by AI")) {
                            state.applyPhotoRecommendations(aiOnly: true)
                        }
                        Button(L10n.t("按 AI + 本地清晰度勾选全部相似组", "Select non-best (AI + sharpness)")) {
                            state.applyPhotoRecommendations(aiOnly: false)
                        }
                        Divider()
                        Button(L10n.t("强制用当前模型重新分析全部组", "Force re-analyze all groups")) {
                            state.prepareAIBatchAnalysis(forceReanalyze: true)
                        }
                        Divider()
                        Button(L10n.t("清空全部勾选", "Clear selection")) {
                            state.selectedPhotoIDsForDeletion.removeAll()
                        }
                    }
                }

                // Only show toolbar Ignored entry before scanning (after scanning, the Ignored tab in the category bar is the single entry)
                if !state.hasScannedPhotos {
                    Button {
                        withAnimation(NeatTheme.snappySpring) {
                            state.activePhotoTab = (state.activePhotoTab == .ignored) ? .similar : .ignored
                        }
                    } label: {
                        let count = state.ignoredPhotoGroups.count + state.ignoredPhotoItems.count
                        Label(count > 0 ? "已忽略 (\(count))" : "已忽略", systemImage: "eye.slash")
                            .lineLimit(1)
                    }
                    .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                    .fixedSize(horizontal: true, vertical: false)
                    .help("查看已忽略的照片缩略图或恢复扫描")
                }

                Button {
                    state.clearPhotoAICache()
                } label: {
                    Label("清缓存", systemImage: "trash")
                        .lineLimit(1)
                }
                .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                .fixedSize(horizontal: true, vertical: false)
                .disabled(state.isAnalyzingPhotosWithAI)
                .help("清空本地 AI 选片分析缓存，下次分析将重新请求大模型")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 2)
        }
        .padding(.bottom, 10)
    }

    // MARK: - Banners

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 9) {
            ZStack {
                Circle()
                    .fill(NeatTheme.brandCoral.opacity(0.20))
                    .frame(width: 24, height: 24)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(NeatTheme.brandCoral)
            }
            Text(message)
                .font(.caption.weight(.medium))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if state.photoSourceType == .photoLibrary && !state.photoLibraryAuthStatus.canReadPhotos {
                Button("打开系统设置") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(NeatSecondaryButtonStyle())
                .fixedSize(horizontal: true, vertical: false)
            }
            ToastCloseButton(helpText: "关闭") {
                withAnimation(NeatTheme.snappySpring) {
                    state.photoErrorMessage = nil
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 9)
        .padding(.vertical, 8)
        .liquidGlassToast(tint: NeatTheme.brandCoral, maxWidth: 540, isCapsule: true)
        .onHover { hovering in
            isErrorBannerHovered = hovering
        }
        .task(id: "\(message)-\(appearance.toastDuration)") {
            let duration = max(appearance.toastDuration, 3.0)
            var elapsed: Double = 0
            while elapsed < duration {
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { return }
                if !isErrorBannerHovered {
                    elapsed += 0.2
                }
            }
            withAnimation(NeatTheme.snappySpring) {
                if state.photoErrorMessage == message {
                    state.photoErrorMessage = nil
                }
            }
        }
    }

    private func aiProgressBanner(_ progress: PhotoScanProgress) -> some View {
        HStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(progress.detail.isEmpty ? progress.phase.title : progress.detail)
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(progress.processedCount) / \(progress.totalCount) 组")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: progress.fractionCompleted)
                    .tint(accent)
            }
            Button("暂停（已自动缓存）") {
                state.cancelPhotoAIAnalysis()
            }
            .buttonStyle(NeatSecondaryButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .neatCard(cornerRadius: 12, isHighlighted: true, accent: accent)
    }

    // MARK: - Main Workspace

    @ViewBuilder
    private var mainBody: some View {
        if state.isScanningPhotos {
            let subtitle = state.photoScanProgress.map { p in
                if p.totalCount > 0 {
                    return "\(p.detail)（\(p.processedCount) / \(p.totalCount)）"
                }
                return p.detail
            } ?? "正在扫描并提取 Apple Vision 特征…"

            VStack(spacing: 14) {
                ScanningRadarView(
                    title: state.photoScanProgress?.phase.title ?? "正在扫描相似照片",
                    subtitle: subtitle,
                    accent: accent,
                    symbol: "photo.stack.fill"
                )
                if let p = state.photoScanProgress, p.totalCount > 0 {
                    ProgressView(value: p.fractionCompleted)
                        .frame(width: 300)
                        .tint(accent)
                }
                Button("停止扫描") {
                    state.cancelPhotoScan()
                }
                .buttonStyle(NeatSecondaryButtonStyle())
                .padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !state.hasScannedPhotos && state.activePhotoTab == .ignored {
            VStack(spacing: 10) {
                HStack {
                    Button {
                        withAnimation(NeatTheme.snappySpring) {
                            state.activePhotoTab = .similar
                        }
                    } label: {
                        Label(L10n.t("返回扫描页", "Back"), systemImage: "chevron.left")
                    }
                    .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                    Spacer()
                    if !state.ignoredPhotoGroups.isEmpty || !state.ignoredPhotoItems.isEmpty {
                        Button(L10n.t("清空全部忽略记录", "Clear All Ignored")) {
                            state.clearAllIgnoredPhotos()
                        }
                        .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                    }
                }
                .padding(.horizontal, 20)

                ignoredPhotosSubpage
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
        } else if !state.hasScannedPhotos {
            NeatEmptyStateView(
                icon: "photo.stack.fill",
                title: "尚未扫描照片",
                subtitle: "支持系统照片图库与本地文件夹。先由本机分组，可选用视觉模型挑出最佳一张。",
                accent: accent,
                actionTitle: state.photoSourceType == .photoLibrary ? "扫描系统照片图库" : "扫描「\(folderTitle)」"
            ) {
                Task { await state.scanSimilarPhotos() }
            }
        } else {
            VStack(spacing: 10) {
                // Category Tab Switcher (Similar / Screenshots / Blurry / Large Videos)
                HStack(spacing: 8) {
                    ForEach(PhotoCleanupTab.allCases) { tab in
                        let isSelected = state.activePhotoTab == tab
                        let count = tabCount(for: tab)
                        Button {
                            withAnimation(NeatTheme.snappySpring) {
                                state.activePhotoTab = tab
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: tab.systemImage)
                                    .font(.caption.weight(.semibold))
                                Text(tab.title)
                                    .font(.caption.weight(.semibold))
                                Text("\(count)")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(
                                        Capsule().fill(isSelected ? Color.white.opacity(0.24) : Color.primary.opacity(0.08))
                                    )
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .foregroundStyle(isSelected ? .white : .secondary)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(isSelected ? AnyShapeStyle(gradient) : AnyShapeStyle(Color.primary.opacity(0.05)))
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    if state.activePhotoTab == .similar && !displayedGroups.isEmpty {
                        // Keyboard Fast-Review Shortcuts
                        HStack(spacing: 6) {
                            Button {
                                stepGroup(delta: -1)
                            } label: {
                                Image(systemName: "chevron.left")
                            }
                            .buttonStyle(NeatSecondaryButtonStyle())
                            .keyboardShortcut(.leftArrow, modifiers: [])
                            .help(L10n.t("上一组 (←)", "Previous Group (←)"))

                            Button {
                                stepGroup(delta: 1)
                            } label: {
                                Image(systemName: "chevron.right")
                            }
                            .buttonStyle(NeatSecondaryButtonStyle())
                            .keyboardShortcut(.rightArrow, modifiers: [])
                            .help(L10n.t("下一组 (→)", "Next Group (→)"))

                            Text(L10n.t("←/→ 切组 · C 对比 · K 留最佳", "←/→ · C Compare · K Best"))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    } else if state.activePhotoTab == .ignored {
                        if !state.ignoredPhotoGroups.isEmpty || !state.ignoredPhotoItems.isEmpty {
                            Button(L10n.t("清空全部忽略记录", "Clear All Ignored")) {
                                state.clearAllIgnoredPhotos()
                            }
                            .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                        }
                    } else if state.activePhotoTab != .similar {
                        let items = flatItems(for: state.activePhotoTab)
                        if !items.isEmpty {
                            Button(L10n.t("全选当前分类", "Select All")) {
                                for item in items { state.selectedPhotoIDsForDeletion.insert(item.id) }
                            }
                            .buttonStyle(NeatSecondaryButtonStyle(compact: true))

                            Button(L10n.t("取消当前分类勾选", "Deselect Category")) {
                                for item in items { state.selectedPhotoIDsForDeletion.remove(item.id) }
                            }
                            .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                        }
                    }
                }
                .padding(.horizontal, 20)

                if state.activePhotoTab == .ignored {
                    ignoredPhotosSubpage
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                } else if state.activePhotoTab == .similar {
                    if state.similarPhotoGroups.isEmpty {
                        NeatEmptyStateView(
                            icon: "checkmark.seal.fill",
                            title: L10n.t("未发现相似照片组", "No Similar Photo Groups Found"),
                            subtitle: L10n.t("已扫描 \(state.totalScannedPhotoCount) 项。你可以切换上方分类查看截图、模糊废片或大视频，或将相似度调为「宽松」。", "Scanned \(state.totalScannedPhotoCount) items. Check Screenshots / Blurry / Large Videos tabs or loosen similarity."),
                            accent: NeatTheme.brandEmerald
                        )
                    } else {
                        HStack(spacing: 14) {
                            // Left: Similar Group List
                            ScrollView {
                                LazyVStack(spacing: 8) {
                                    ForEach(displayedGroups) { group in
                                        SimilarGroupListRow(
                                            group: group,
                                            isSelected: state.selectedPhotoGroup?.id == group.id,
                                            selectedDeleteCount: group.photos.filter { state.selectedPhotoIDsForDeletion.contains($0.id) }.count,
                                            loader: state.photoCleanerEngine.imageLoader,
                                            accent: accent
                                        ) {
                                            state.selectedPhotoGroupID = group.id
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .frame(width: 230)

                            // Right: Group Comparison Workspace
                            if let activeGroup = state.selectedPhotoGroup {
                                groupDetailPane(activeGroup)
                                    .frame(minWidth: 0, maxWidth: .infinity)
                            } else {
                                Text(L10n.t("请在左侧选择一组相似照片", "Select a similar group on the left"))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                    }
                } else {
                    flatCategoryGrid(items: flatItems(for: state.activePhotoTab), tab: state.activePhotoTab)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                }
            }
        }
    }

    // MARK: - Group Detail Comparison Pane

    private func groupDetailPane(_ group: SimilarPhotoGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Group header + AI summary
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("\(group.photos.count) 张相似")
                        .font(.headline)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Text("·")
                        .foregroundStyle(.quaternary)
                    Text(Self.dateFormatter.string(from: group.captureDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    NeatBadgePill(text: "可省 \(ByteFormat.string(from: group.reclaimableBytes))", color: accent)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 4)

                    if group.photos.count >= 2 {
                        let validCompareIDs = compareSelectedIDs.filter { id in
                            group.photos.contains(where: { $0.id == id })
                        }
                        let canCompare = validCompareIDs.count >= 2 && validCompareIDs.count <= 4
                        let compareTitle: String = switch validCompareIDs.count {
                        case 2: L10n.t("双图对比 (2)", "Compare (2)")
                        case 3: L10n.t("三图对比 (3)", "Compare (3)")
                        case 4: L10n.t("四图对比 (4)", "Compare (4)")
                        default: L10n.t("并排对比", "Compare")
                        }
                        Button {
                            guard canCompare else { return }
                            guard state.requireProEntitlement(featureName: L10n.t("多图并排对比", "Multi-Photo Compare")) else { return }
                            multiCompareSession = PhotoMultiCompareSession(group: group, initialPhotoIDs: validCompareIDs)
                        } label: {
                            HStack(spacing: 5) {
                                Label(
                                    compareTitle,
                                    systemImage: validCompareIDs.count >= 3 ? "square.grid.2x2.fill" : "rectangle.split.2x1.fill"
                                )
                                .lineLimit(1)
                                NeatProBadge()
                            }
                        }
                        .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(!canCompare)
                        .keyboardShortcut("c", modifiers: [])
                        .help(canCompare
                              ? L10n.t("打开多图对比视图（快捷键 C）", "Open multi-photo compare view (C)")
                              : L10n.t("请先单击选择 2～4 张照片后再对比", "Select 2–4 photos below to compare"))
                    }

                    if let recID = group.recommendedBestID {
                        Button {
                            state.keepOnlyPhoto(recID, in: group)
                        } label: {
                            Label(L10n.t("仅留最佳", "Keep Best"), systemImage: "checkmark.circle")
                                .lineLimit(1)
                        }
                        .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                        .fixedSize(horizontal: true, vertical: false)
                        .keyboardShortcut("k", modifiers: [])
                        .help(L10n.t("保留本组推荐最佳，勾选其余待删 (快捷键 K)", "Keep recommended best and select others (K)"))
                    }

                    Button {
                        withAnimation(NeatTheme.snappySpring) {
                            state.ignorePhotoGroupPermanently(group)
                        }
                    } label: {
                        Label(L10n.t("不再提示", "Ignore"), systemImage: "checkmark.shield")
                            .lineLimit(1)
                    }
                    .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                    .fixedSize(horizontal: true, vertical: false)
                    .help(L10n.t("本组照片全部保留且下次不再扫描提示；若勾选删除部分并保留多张，清理后也会自动不再提示", "Keep all photos in this group and hide from future scans"))

                    Button {
                        Task { await state.analyzeSinglePhotoGroup(group, forceReanalyze: true) }
                    } label: {
                        HStack(spacing: 5) {
                            if state.analyzingSinglePhotoGroupID == group.id {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text(group.aiResult == nil ? L10n.t("AI 分析", "Analyze") : L10n.t("重析", "Re-run"))
                                .lineLimit(1)
                            NeatProBadge()
                        }
                    }
                    .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(state.analyzingSinglePhotoGroupID != nil || state.isAnalyzingPhotosWithAI)
                }

                if let ai = group.aiResult {
                    if ai.isLowConfidence {
                        let marginText = ai.topScoreMargin.map { String(format: "%.1f", $0) } ?? "< 5"
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(NeatTheme.brandAmber)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("两张都很接近，建议人工确认")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(NeatTheme.brandAmber)
                                    NeatBadgePill(text: "分差 \(marginText) 分 · 未自动勾选", color: NeatTheme.brandAmber)
                                }
                                Text(ai.summaryReason)
                                    .font(.subheadline)
                                Text("为防止误删，本组未自动勾选待清理照片；请点击照片放大对比后手动勾选，或点击「仅留此张」。")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(NeatTheme.brandAmber.opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(NeatTheme.brandAmber.opacity(0.38), lineWidth: 1)
                        )
                    } else {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "sparkles")
                                .foregroundStyle(NeatTheme.brandEmerald)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("AI 选片结论（\(ai.modelUsed)）")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(NeatTheme.brandEmerald)
                                Text(ai.summaryReason)
                                    .font(.subheadline)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(NeatTheme.brandEmerald.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(NeatTheme.brandEmerald.opacity(0.28), lineWidth: 1)
                        )
                    }
                } else if let aiErr = group.aiError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(NeatTheme.brandCoral)
                        Text("分析失败：\(aiErr)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(NeatTheme.brandCoral.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                } else {
                    Text("单击选中 2~4 张可并排或田字格对比，双击可全屏预览（←/→ 切图）。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .neatCard(cornerRadius: 14)

            // Photo Comparison Grid
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(Array(group.photos.enumerated()), id: \.element.id) { idx, photo in
                        let isMarkedDelete = state.selectedPhotoIDsForDeletion.contains(photo.id)
                        let isAIBest = group.aiResult?.bestPhotoID == photo.id
                        let isLocalBest = group.aiResult == nil && group.localBestPhotoID == photo.id
                        let eval = group.aiResult?.evaluations[photo.id]
                        let compareOrder = compareSelectedIDs.firstIndex(of: photo.id).map { $0 + 1 }

                        PhotoComparisonCard(
                            index: idx + 1,
                            photo: photo,
                            isMarkedForDeletion: isMarkedDelete,
                            isAIBest: isAIBest,
                            isLocalBest: isLocalBest,
                            compareOrder: compareOrder,
                            isCompareSelectable: true,
                            evaluation: eval,
                            loader: state.photoCleanerEngine.imageLoader,
                            accent: accent,
                            onToggleCompare: {
                                toggleCompareSelection(photo.id, in: group)
                            },
                            onToggleDeletion: {
                                togglePhotoSelection(photo.id)
                            },
                            onKeepOnlyThis: {
                                state.keepOnlyPhoto(photo.id, in: group)
                            },
                            onInspect: {
                                lightboxSession = PhotoLightboxSession(
                                    photos: group.photos,
                                    initialPhotoID: photo.id,
                                    group: group
                                )
                            }
                        )
                    }
                }
                .padding(2)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Bottom Dock

    private var bottomDock: some View {
        FloatingBottomDock {
            if state.photoSourceType == .photoLibrary {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(NeatTheme.brandEmerald)
                    Text("将移入系统照片「最近删除」（30 天内可恢复并同步 iCloud）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            } else {
                DeletionModeBar(mode: $state.deletionMode, compact: true)
                Spacer(minLength: 6)
            }

            HStack(spacing: 5) {
                Text("已勾选清理 \(state.selectedPhotoIDsForDeletion.count) 张")
                    .foregroundStyle(.secondary)
                Text("·").foregroundStyle(.quaternary)
                Text(ByteFormat.string(from: state.selectedPhotoDeletionSize))
                    .fontWeight(.semibold)
                    .foregroundStyle(accent)
            }
            .font(.subheadline.monospacedDigit())
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .contentTransition(.numericText())

            Button(state.photoSourceType == .photoLibrary ? "移至最近删除" : (state.deletionMode == .permanentDelete ? "永久删除选中照片" : "清理选中照片")) {
                state.requestCleanSelectedPhotos()
            }
            .buttonStyle(NeatPrimaryButtonStyle(
                gradient: (state.photoSourceType == .localFolder && state.deletionMode == .permanentDelete)
                    ? NeatTheme.destructiveGradient
                    : gradient
            ))
            .fixedSize(horizontal: true, vertical: false)
            .disabled(state.selectedPhotoIDsForDeletion.isEmpty || state.isDeleting)
        }
    }

    // MARK: - Flat Category Grid (Screenshots / Blurry / Large Videos)

    private func tabCount(for tab: PhotoCleanupTab) -> Int {
        switch tab {
        case .similar: return state.similarPhotoGroups.count
        case .screenshots: return state.screenshotPhotos.count
        case .blurry: return state.blurryPhotos.count
        case .largeVideos: return state.largeVideoItems.count
        case .ignored: return state.ignoredPhotoGroups.count + state.ignoredPhotoItems.count
        }
    }

    private func flatItems(for tab: PhotoCleanupTab) -> [PhotoItem] {
        switch tab {
        case .similar, .ignored: return []
        case .screenshots: return state.screenshotPhotos
        case .blurry: return state.blurryPhotos
        case .largeVideos: return state.largeVideoItems
        }
    }

    private func stepGroup(delta: Int) {
        let groups = displayedGroups
        guard !groups.isEmpty else { return }
        if let current = state.selectedPhotoGroup,
           let idx = groups.firstIndex(where: { $0.id == current.id }) {
            let nextIdx = max(0, min(groups.count - 1, idx + delta))
            state.selectedPhotoGroupID = groups[nextIdx].id
        } else {
            state.selectedPhotoGroupID = groups.first?.id
        }
    }

    @ViewBuilder
    private func flatCategoryGrid(items: [PhotoItem], tab: PhotoCleanupTab) -> some View {
        if items.isEmpty {
            NeatEmptyStateView(
                icon: "checkmark.seal.fill",
                title: L10n.t("未发现\(tab.title)", "No \(tab.title) Found"),
                subtitle: L10n.t("当前扫描范围内没有符合条件的项目。", "No matching items in the current scan scope."),
                accent: NeatTheme.brandEmerald
            )
        } else {
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 210, maximum: 290), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                        let isMarkedDelete = state.selectedPhotoIDsForDeletion.contains(item.id)
                        PhotoComparisonCard(
                            index: idx + 1,
                            photo: item,
                            isMarkedForDeletion: isMarkedDelete,
                            isAIBest: false,
                            isLocalBest: false,
                            compareOrder: nil,
                            isCompareSelectable: false,
                            evaluation: tab == .blurry
                                ? PhotoEvaluationItem(
                                    photoID: item.id,
                                    score: min(55, (item.sharpnessScore ?? 0)),
                                    note: L10n.t("画面清晰度偏低（约 \(Int((item.sharpnessScore ?? 0).rounded()))）", "Low sharpness (~\(Int((item.sharpnessScore ?? 0).rounded())))"),
                                    issues: [L10n.t("模糊", "Blurry")]
                                )
                                : nil,
                            loader: state.photoCleanerEngine.imageLoader,
                            accent: accent,
                            onToggleCompare: nil,
                            onToggleDeletion: {
                                togglePhotoSelection(item.id)
                            },
                            onKeepOnlyThis: {
                                state.selectedPhotoIDsForDeletion.remove(item.id)
                            },
                            onInspect: {
                                lightboxSession = PhotoLightboxSession(
                                    photos: items,
                                    initialPhotoID: item.id,
                                    group: nil
                                )
                            }
                        )
                    }
                }
                .padding(2)
            }
        }
    }

    // MARK: - Ignored Photos Subpage (with Aspect-Fit Thumbnails)

    @ViewBuilder
    private var ignoredPhotosSubpage: some View {
        if state.ignoredPhotoGroups.isEmpty && state.ignoredPhotoItems.isEmpty {
            NeatEmptyStateView(
                icon: "checkmark.shield",
                title: L10n.t("暂无已忽略照片", "No Ignored Photos"),
                subtitle: L10n.t("在相似照片组点击「不再提示」后，该组缩略图会保存在这里，后续扫描将自动跳过；随时可点击「恢复扫描」。", "Groups marked as Ignore appear here with thumbnails and are skipped in future scans until restored."),
                accent: accent
            )
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !state.ignoredPhotoGroups.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L10n.t("已忽略的相似照片组（\(state.ignoredPhotoGroups.count) 组）", "Ignored Similar Groups (\(state.ignoredPhotoGroups.count))"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)

                            ForEach(state.ignoredPhotoGroups) { group in
                                let isExpanded = expandedIgnoredGroupIDs.contains(group.id)
                                let visibleCount = isExpanded ? group.photoIDs.count : min(6, group.photoIDs.count)
                                let overflowCount = max(0, group.photoIDs.count - visibleCount)

                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 10) {
                                        Image(systemName: "photo.stack.fill")
                                            .foregroundStyle(accent)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(group.displayTitle)
                                                .font(.subheadline.weight(.semibold))
                                                .lineLimit(1)
                                            Text("\(group.photoIDs.count) 张照片 · 忽略于 \(Self.dateFormatter.string(from: group.createdAt))")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if group.photoIDs.count > 6 {
                                            Button(isExpanded ? L10n.t("收起", "Collapse") : L10n.t("展开全部 (\(group.photoIDs.count))", "Show All (\(group.photoIDs.count))")) {
                                                withAnimation(NeatTheme.snappySpring) {
                                                    if isExpanded {
                                                        expandedIgnoredGroupIDs.remove(group.id)
                                                    } else {
                                                        expandedIgnoredGroupIDs.insert(group.id)
                                                    }
                                                }
                                            }
                                            .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                                        }
                                        Button(L10n.t("恢复扫描", "Restore")) {
                                            withAnimation(NeatTheme.snappySpring) {
                                                state.restoreIgnoredPhotoGroup(id: group.id)
                                            }
                                        }
                                        .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                                    }

                                    // Aspect-fit thumbnail strip (96x96 frames, up to 6 visible by default)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(Array(group.photoIDs.prefix(visibleCount)), id: \.self) { pid in
                                                AsyncPhotoIDThumbnailView(
                                                    photoID: pid,
                                                    maxDimension: 260,
                                                    loader: state.photoCleanerEngine.imageLoader
                                                )
                                                .frame(width: 96, height: 96)
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8)
                                                )
                                                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                                .onTapGesture {
                                                    inspectingIgnoredID = pid
                                                }
                                                .help(L10n.t("点击查看大图", "Click to preview"))
                                            }

                                            if overflowCount > 0 {
                                                Button {
                                                    withAnimation(NeatTheme.snappySpring) {
                                                        _ = expandedIgnoredGroupIDs.insert(group.id)
                                                    }
                                                } label: {
                                                    VStack(spacing: 4) {
                                                        Text("+\(overflowCount)")
                                                            .font(.title3.bold().monospacedDigit())
                                                            .foregroundStyle(accent)
                                                        Text(L10n.t("展开查看", "More"))
                                                            .font(.caption2)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                    .frame(width: 84, height: 96)
                                                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                            .strokeBorder(accent.opacity(0.32), lineWidth: 1)
                                                    )
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }
                                .padding(12)
                                .neatCard(cornerRadius: 13)
                            }
                        }
                    }

                    if !state.ignoredPhotoItems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L10n.t("已忽略的单张照片（\(state.ignoredPhotoItems.count) 张）", "Ignored Single Photos (\(state.ignoredPhotoItems.count))"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)

                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 156, maximum: 210), spacing: 12)],
                                spacing: 12
                            ) {
                                ForEach(state.ignoredPhotoItems) { item in
                                    VStack(alignment: .leading, spacing: 8) {
                                        AsyncPhotoIDThumbnailView(
                                            photoID: item.id,
                                            maxDimension: 320,
                                            loader: state.photoCleanerEngine.imageLoader
                                        )
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 135)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .onTapGesture {
                                            inspectingIgnoredID = item.id
                                        }

                                        Text(item.displayName)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(1)
                                            .truncationMode(.middle)

                                        HStack {
                                            Text(Self.dateFormatter.string(from: item.createdAt))
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                            Spacer()
                                            Button(L10n.t("恢复", "Restore")) {
                                                withAnimation(NeatTheme.snappySpring) {
                                                    state.restoreIgnoredPhotoItem(id: item.id)
                                                }
                                            }
                                            .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                                        }
                                    }
                                    .padding(10)
                                    .neatCard(cornerRadius: 12)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Helpers

    private func toggleCompareSelection(_ id: String, in group: SimilarPhotoGroup) {
        // Keep only IDs belonging to current group
        var current = compareSelectedIDs.filter { existing in
            group.photos.contains(where: { $0.id == existing })
        }
        withAnimation(NeatTheme.snappySpring) {
            if let idx = current.firstIndex(of: id) {
                current.remove(at: idx)
            } else {
                if current.count >= 4 {
                    state.statusMessage = L10n.t("最多同时选择 4 张照片进行对比", "You can select up to 4 photos to compare")
                    return
                }
                current.append(id)
            }
            compareSelectedIDs = current
        }
    }

    private func togglePhotoSelection(_ id: String) {
        withAnimation(NeatTheme.snappySpring) {
            if state.selectedPhotoIDsForDeletion.contains(id) {
                state.selectedPhotoIDsForDeletion.remove(id)
            } else {
                state.selectedPhotoIDsForDeletion.insert(id)
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择要清理相似照片的文件夹"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = state.photoLocalFolderURL
        if panel.runModal() == .OK, let url = panel.url {
            state.photoLocalFolderURL = url
            Task { await state.scanSimilarPhotos() }
        }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()
}

// MARK: - Left Group List Row

private struct SimilarGroupListRow: View {
    let group: SimilarPhotoGroup
    let isSelected: Bool
    let selectedDeleteCount: Int
    let loader: PhotoImageLoader
    let accent: Color
    let onSelect: () -> Void

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                if let first = group.photos.first {
                    AsyncPhotoThumbnailView(photo: first, maxDimension: 120, loader: loader)
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text("\(group.photos.count) 张相似")
                            .font(.subheadline.weight(.semibold))
                        if group.isAILowConfidence {
                            NeatBadgePill(text: "需人工确认", color: NeatTheme.brandAmber)
                        } else if group.aiResult != nil {
                            NeatBadgePill(text: "AI 已选", color: NeatTheme.brandEmerald)
                        } else if group.aiError != nil {
                            NeatBadgePill(text: "失败", color: NeatTheme.brandCoral)
                        }
                    }

                    Text(Self.dateFormatter.string(from: group.captureDate))
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        Text("可省 \(ByteFormat.string(from: group.reclaimableBytes))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(accent)
                        if selectedDeleteCount > 0 {
                            Text("· 已勾 \(selectedDeleteCount) 张")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()
            }
            .padding(9)
            .neatCard(cornerRadius: 12, isHighlighted: isSelected, accent: accent)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Right Photo Comparison Card

private struct PhotoComparisonCard: View {
    let index: Int
    let photo: PhotoItem
    let isMarkedForDeletion: Bool
    let isAIBest: Bool
    let isLocalBest: Bool
    let compareOrder: Int?
    let isCompareSelectable: Bool
    let evaluation: PhotoEvaluationItem?
    let loader: PhotoImageLoader
    let accent: Color
    let onToggleCompare: (() -> Void)?
    let onToggleDeletion: () -> Void
    let onKeepOnlyThis: () -> Void
    let onInspect: () -> Void

    var body: some View {
        let isCompareSelected = compareOrder != nil
        VStack(alignment: .leading, spacing: 8) {
            // Thumbnail with original aspect ratio (never cropped) + overlay badges
            AsyncPhotoThumbnailView(photo: photo, maxDimension: 520, loader: loader)
                .frame(maxWidth: .infinity)
                .frame(height: 210)
                .opacity(isMarkedForDeletion ? 0.65 : 1.0)
                .overlay {
                    if photo.isVideo {
                        ZStack {
                            Circle()
                                .fill(.ultraThinMaterial)
                                .frame(width: 44, height: 44)
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
                            Image(systemName: "play.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .offset(x: 1.5)
                        }
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
                        .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .top) {
                    // Top badges: left (#index + best tag), right (score + optional compare badge stacked neatly)
                    HStack(alignment: .top, spacing: 6) {
                        HStack(spacing: 5) {
                            Text("#\(index)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(.ultraThinMaterial, in: Capsule())

                            if isAIBest {
                                Label("AI 最佳", systemImage: "sparkles")
                                    .font(.caption2.weight(.bold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(NeatTheme.brandEmerald, in: Capsule())
                            } else if isLocalBest {
                                Label("清晰度优先", systemImage: "camera.aperture")
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(NeatTheme.brandBlue, in: Capsule())
                            }
                        }

                        Spacer(minLength: 4)

                        VStack(alignment: .trailing, spacing: 5) {
                            if let score = evaluation?.score {
                                Text("\(Int(score.rounded())) 分")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(score >= 80 ? NeatTheme.brandEmerald : (score >= 60 ? NeatTheme.brandAmber : NeatTheme.brandCoral), in: Capsule())
                            }

                            if let compareOrder {
                                Label("对比 #\(compareOrder)", systemImage: "checkmark.circle.fill")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(accent, in: Capsule())
                                    .shadow(color: accent.opacity(0.45), radius: 4, y: 1)
                            }
                        }
                    }
                    .padding(8)
                }
                .overlay(alignment: .bottom) {
                    // Bottom-right zoom, format badges & cloud indicator
                    HStack(spacing: 4) {
                        if photo.isLivePhoto {
                            Text("LIVE")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        if photo.isRAW {
                            Text("RAW")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(NeatTheme.brandIndigo.opacity(0.85), in: Capsule())
                                .foregroundStyle(.white)
                        }
                        if photo.isHDR {
                            Text("HDR")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        if let dur = photo.durationText {
                            Label(dur, systemImage: "video.fill")
                                .font(.system(size: 9, weight: .semibold).monospacedDigit())
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        if photo.isCloudAsset {
                            Image(systemName: "icloud")
                                .font(.caption2)
                                .padding(4)
                                .background(.ultraThinMaterial, in: Circle())
                                .help("iCloud")
                        }
                        if photo.isFavorite {
                            Image(systemName: "heart.fill")
                                .font(.caption2)
                                .foregroundStyle(NeatTheme.brandRose)
                                .padding(4)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        Spacer()
                        Button(action: onInspect) {
                            Image(systemName: photo.isVideo ? "play.rectangle.fill" : "arrow.up.left.and.arrow.down.right")
                                .font(.caption2.weight(.semibold))
                                .padding(6.5)
                                .background(.ultraThinMaterial, in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                        .help(photo.isVideo ? L10n.t("预览播放视频", "Play video preview") : L10n.t("全屏放大预览（支持 ←/→ 切图）", "Inspect full resolution (←/→ to navigate)"))
                    }
                    .padding(8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isCompareSelected ? accent.opacity(0.85) : Color.primary.opacity(0.06), lineWidth: isCompareSelected ? 2 : 0.8)
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onTapGesture(count: 2) {
                    onInspect()
                }
                .onTapGesture(count: 1) {
                    if isCompareSelectable, let onToggleCompare {
                        onToggleCompare()
                    } else {
                        onInspect()
                    }
                }

            // Metadata & AI evaluation note
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(photo.filename)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(ByteFormat.string(from: photo.fileSize))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Text(photo.resolutionText)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                if let eval = evaluation {
                    if !eval.note.isEmpty {
                        Text(eval.note)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                    }
                    if !eval.issues.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(eval.issues.prefix(3), id: \.self) { issue in
                                NeatBadgePill(text: issue, color: NeatTheme.brandAmber)
                            }
                        }
                    }
                }
            }

            Divider().opacity(0.4)

            // Action row
            HStack(spacing: 8) {
                Button(action: onToggleDeletion) {
                    HStack(spacing: 5) {
                        Image(systemName: isMarkedForDeletion ? "trash.fill" : "checkmark.circle.fill")
                            .foregroundStyle(isMarkedForDeletion ? NeatTheme.brandCoral : NeatTheme.brandEmerald)
                        Text(isMarkedForDeletion ? "待清理" : "保留")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isMarkedForDeletion ? NeatTheme.brandCoral : NeatTheme.brandEmerald)
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Button("仅留此张") {
                    onKeepOnlyThis()
                }
                .buttonStyle(.plain)
                .font(.caption2.weight(.medium))
                .foregroundStyle(accent)

                if let url = photo.fileURL {
                    NeatIconActionButton(systemImage: "magnifyingglass", helpText: "在访达中显示", tint: .secondary) {
                        RunningAppController.revealInFinder(url)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neatCard(
            cornerRadius: 14,
            isHighlighted: isCompareSelected || isAIBest || isMarkedForDeletion,
            accent: isCompareSelected ? accent : (isMarkedForDeletion ? NeatTheme.brandCoral : NeatTheme.brandEmerald)
        )
    }
}

// MARK: - Async Thumbnail Renderers (Original Aspect Ratio)

private struct AsyncPhotoThumbnailView: View {
    let photo: PhotoItem
    let maxDimension: Int
    let loader: PhotoImageLoader

    @State private var image: NSImage?
    @State private var isLoading = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.black.opacity(0.28) : Color.black.opacity(0.055))
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                } else if isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: photo.isVideo ? "video" : "photo")
                        .foregroundStyle(.tertiary)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: "\(photo.id)-\(maxDimension)") {
                isLoading = true
                if let cg = await loader.loadCGImage(for: photo, maxPixelDimension: maxDimension, allowNetwork: true) {
                    image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
                isLoading = false
            }
    }
}

private struct AsyncPhotoIDThumbnailView: View {
    let photoID: String
    let maxDimension: Int
    let loader: PhotoImageLoader

    @State private var image: NSImage?
    @State private var isLoading = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.black.opacity(0.28) : Color.black.opacity(0.055))
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                } else if isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.tertiary)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: "\(photoID)-\(maxDimension)") {
                isLoading = true
                if let cg = await loader.loadCGImage(forPhotoID: photoID, maxPixelDimension: maxDimension, allowNetwork: true) {
                    image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
                isLoading = false
            }
    }
}

private struct IgnoredPreviewToken: Identifiable {
    let id: String
}

private struct IgnoredPhotoPreviewSheet: View {
    let photoID: String
    let loader: PhotoImageLoader

    @Environment(\.dismiss) private var dismiss
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.t("已忽略照片预览", "Ignored Photo Preview"))
                    .font(.headline)
                Spacer()
                Button(L10n.t("关闭", "Close")) { dismiss() }
                    .buttonStyle(NeatSecondaryButtonStyle())
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(14)

            Divider()

            ZStack {
                Color.black.opacity(0.92)
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(16)
                } else {
                    ProgressView(L10n.t("正在加载高清预览图…", "Loading preview…"))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 960, height: 700)
        .task(id: photoID) {
            if let cg = await loader.loadCGImage(forPhotoID: photoID, maxPixelDimension: 1800, allowNetwork: true) {
                image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
    }
}

// MARK: - High-Res Photo & Video Inspection Lightbox (Keyboard ←/→ Navigation)

private struct PhotoLightboxSheet: View {
    let photos: [PhotoItem]
    let group: SimilarPhotoGroup?
    let loader: PhotoImageLoader
    let selectedDeletionIDs: Set<String>
    let onToggleDeletion: (String) -> Void
    let onKeepOnlyThis: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var currentIndex: Int
    @State private var image: NSImage?
    @State private var player: AVPlayer?
    @State private var isLoadingMedia = false

    init(
        photos: [PhotoItem],
        initialPhotoID: String,
        group: SimilarPhotoGroup?,
        loader: PhotoImageLoader,
        selectedDeletionIDs: Set<String>,
        onToggleDeletion: @escaping (String) -> Void,
        onKeepOnlyThis: @escaping (String) -> Void
    ) {
        self.photos = photos
        self.group = group
        self.loader = loader
        self.selectedDeletionIDs = selectedDeletionIDs
        self.onToggleDeletion = onToggleDeletion
        self.onKeepOnlyThis = onKeepOnlyThis
        let idx = photos.firstIndex(where: { $0.id == initialPhotoID }) ?? 0
        self._currentIndex = State(initialValue: idx)
    }

    private var currentPhoto: PhotoItem? {
        guard photos.indices.contains(currentIndex) else { return nil }
        return photos[currentIndex]
    }

    private var canGoPrev: Bool { currentIndex > 0 }
    private var canGoNext: Bool { currentIndex < photos.count - 1 }

    var body: some View {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let sheetWidth = max(920, min(screen.width * 0.84, 1280))
        let sheetHeight = max(680, min(screen.height * 0.84, 860))

        VStack(spacing: 0) {
            // Header toolbar
            HStack(spacing: 10) {
                if let photo = currentPhoto {
                    if photos.count > 1 {
                        Text("\(currentIndex + 1) / \(photos.count)")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(NeatTheme.accent(for: .photoCleaner).opacity(0.16), in: Capsule())
                            .foregroundStyle(NeatTheme.accent(for: .photoCleaner))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(photo.filename)
                                .font(.headline)
                                .lineLimit(1)
                            if photo.isVideo, let dur = photo.durationText {
                                NeatBadgePill(text: dur, color: NeatTheme.brandIndigo, icon: "video.fill")
                            }
                        }
                        Text("\(photo.resolutionText) · \(ByteFormat.string(from: photo.fileSize))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    let marked = selectedDeletionIDs.contains(photo.id)
                    Button {
                        onToggleDeletion(photo.id)
                    } label: {
                        Label(
                            marked ? L10n.t("改为保留", "Keep") : L10n.t("标记待清理", "Mark Delete"),
                            systemImage: marked ? "checkmark.circle.fill" : "trash"
                        )
                        .foregroundStyle(marked ? NeatTheme.brandEmerald : NeatTheme.brandCoral)
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())

                    if group != nil {
                        Button(L10n.t("本组仅留此张", "Keep Only This")) {
                            onKeepOnlyThis(photo.id)
                        }
                        .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .photoCleaner)))
                    }
                } else {
                    Spacer()
                }

                Button(L10n.t("关闭", "Close")) {
                    player?.pause()
                    dismiss()
                }
                .buttonStyle(NeatSecondaryButtonStyle())
                .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // Main Media Stage (Image or Video) + Left/Right Navigation Overlays
            ZStack {
                Color.black.opacity(0.94)

                if let photo = currentPhoto {
                    if photo.isVideo {
                        if let player {
                            VideoPlayer(player: player)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ProgressView(L10n.t("正在加载视频…", "Loading video…"))
                                .foregroundStyle(.white)
                        }
                    } else if let image {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(16)
                    } else {
                        ProgressView(L10n.t("正在加载高清预览图…", "Loading full-res preview…"))
                            .foregroundStyle(.white)
                    }
                }

                // Floating Left / Right navigation arrows
                if photos.count > 1 {
                    HStack {
                        Button {
                            step(-1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(.ultraThinMaterial, in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.leftArrow, modifiers: [])
                        .disabled(!canGoPrev)
                        .opacity(canGoPrev ? 0.92 : 0.25)
                        .padding(.leading, 14)
                        .help(L10n.t("上一张 (←)", "Previous (←)"))

                        Spacer()

                        Button {
                            step(1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(.ultraThinMaterial, in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.rightArrow, modifiers: [])
                        .disabled(!canGoNext)
                        .opacity(canGoNext ? 0.92 : 0.25)
                        .padding(.trailing, 14)
                        .help(L10n.t("下一张 (→)", "Next (→)"))
                    }
                    .padding(.vertical, 60)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Filmstrip for quick jumping
            if photos.count > 1 && photos.count <= 24 {
                Divider()
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(photos.enumerated()), id: \.element.id) { idx, item in
                                let isCurrent = idx == currentIndex
                                let isMarked = selectedDeletionIDs.contains(item.id)
                                Button {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        currentIndex = idx
                                    }
                                } label: {
                                    AsyncPhotoThumbnailView(photo: item, maxDimension: 140, loader: loader)
                                        .frame(width: 58, height: 58)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .strokeBorder(
                                                    isCurrent ? NeatTheme.accent(for: .photoCleaner) : (isMarked ? NeatTheme.brandCoral.opacity(0.75) : Color.primary.opacity(0.12)),
                                                    lineWidth: isCurrent ? 2.2 : 1
                                                )
                                        )
                                        .opacity(isCurrent ? 1.0 : 0.72)
                                }
                                .buttonStyle(.plain)
                                .id(idx)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: currentIndex) { _, newIdx in
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(newIdx, anchor: .center)
                        }
                    }
                }
                .background(.ultraThinMaterial)
            }
        }
        .frame(width: sheetWidth, height: sheetHeight)
        .onDisappear {
            player?.pause()
            player = nil
        }
        .task(id: currentPhoto?.id) {
            player?.pause()
            player = nil
            image = nil
            guard let photo = currentPhoto else { return }
            isLoadingMedia = true
            defer { isLoadingMedia = false }

            if photo.isVideo {
                if let playerItem = await loader.loadAVPlayerItem(for: photo) {
                    let avPlayer = AVPlayer(playerItem: playerItem)
                    player = avPlayer
                    avPlayer.play()
                }
            } else {
                let targetDim = photo.isCloudAsset ? 1800 : 0
                if let cg = await loader.loadCGImage(for: photo, maxPixelDimension: targetDim, allowNetwork: true) {
                    image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
            }
        }
    }

    private func step(_ delta: Int) {
        let next = max(0, min(photos.count - 1, currentIndex + delta))
        if next != currentIndex {
            withAnimation(.easeOut(duration: 0.14)) {
                currentIndex = next
            }
        }
    }
}

// MARK: - Multi-Photo (2 Side-by-Side / 3–4 Grid 2x2) Compare Sheet with Synced & Per-Photo Zoom

private struct PhotoMultiCompareSheet: View {
    let group: SimilarPhotoGroup
    let loader: PhotoImageLoader
    let selectedDeletionIDs: Set<String>
    let onToggleDeletion: (String) -> Void
    let onKeepOnly: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var slotIndices: [Int]
    @State private var slotImages: [Int: NSImage] = [:]
    @State private var globalZoomScale: CGFloat = 1.0
    @State private var globalPanOffset: CGSize = .zero
    @State private var individualZooms: [Int: CGFloat] = [:]
    @State private var individualPans: [Int: CGSize] = [:]
    @State private var individualDragStarts: [Int: CGSize] = [:]

    init(
        group: SimilarPhotoGroup,
        initialPhotoIDs: [String],
        loader: PhotoImageLoader,
        selectedDeletionIDs: Set<String>,
        onToggleDeletion: @escaping (String) -> Void,
        onKeepOnly: @escaping (String) -> Void
    ) {
        self.group = group
        self.loader = loader
        self.selectedDeletionIDs = selectedDeletionIDs
        self.onToggleDeletion = onToggleDeletion
        self.onKeepOnly = onKeepOnly

        var resolved: [Int] = initialPhotoIDs.compactMap { id in
            group.photos.firstIndex(where: { $0.id == id })
        }
        if resolved.count < 2 {
            resolved = Array(0..<min(2, group.photos.count))
        }
        if resolved.count > 4 {
            resolved = Array(resolved.prefix(4))
        }
        self._slotIndices = State(initialValue: resolved)
    }

    private var isFourGrid: Bool {
        slotIndices.count >= 3
    }

    private var hasAnyZoomOrPan: Bool {
        globalZoomScale > 1.0
            || globalPanOffset != .zero
            || individualZooms.values.contains(where: { $0 != 1.0 })
            || individualPans.values.contains(where: { $0 != .zero })
    }

    var body: some View {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let sheetWidth = max(1180, min(screen.width * 0.92, 1520))
        let sheetHeight = max(760, min(screen.height * 0.88, 960))

        VStack(spacing: 0) {
            // Top Controls Bar
            HStack(spacing: 12) {
                Label(
                    isFourGrid
                        ? L10n.t("田字格多图对比（\(slotIndices.count) 张）", "2×2 Multi-Photo Compare (\(slotIndices.count))")
                        : L10n.t("双图同步缩放对比", "Side-by-Side Synced Compare"),
                    systemImage: isFourGrid ? "square.grid.2x2.fill" : "rectangle.split.2x1.fill"
                )
                .font(.headline)

                Text(L10n.t("支持同步缩放，也可单图放大或双击 2.5× 查看细节", "Synced zoom, per-photo zoom, or double-click 2.5×"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                HStack(spacing: 8) {
                    Text(L10n.t("同步缩放", "Sync Zoom"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $globalZoomScale, in: 1.0...5.0, step: 0.25)
                        .frame(width: 145)
                    Text(String(format: "%.1f×", globalZoomScale))
                        .font(.caption.monospacedDigit())
                        .frame(width: 34)
                    if hasAnyZoomOrPan {
                        Button(L10n.t("全部重置", "Reset All")) {
                            withAnimation(NeatTheme.snappySpring) {
                                globalZoomScale = 1.0
                                globalPanOffset = .zero
                                individualZooms = [:]
                                individualPans = [:]
                                individualDragStarts = [:]
                            }
                        }
                        .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                    }
                }

                Button(L10n.t("关闭", "Close")) { dismiss() }
                    .buttonStyle(NeatSecondaryButtonStyle())
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .zIndex(10)

            Divider()

            // Dynamic 2-Split or 2x2 Grid Layout
            if !isFourGrid {
                HStack(spacing: 2) {
                    ForEach(0..<slotIndices.count, id: \.self) { slot in
                        compareCell(slot: slot)
                    }
                }
                .background(Color.black.opacity(0.94))
            } else {
                VStack(spacing: 2) {
                    HStack(spacing: 2) {
                        compareCell(slot: 0)
                        compareCell(slot: 1)
                    }
                    HStack(spacing: 2) {
                        compareCell(slot: 2)
                        if slotIndices.count > 3 {
                            compareCell(slot: 3)
                        } else {
                            ZStack {
                                Color.black.opacity(0.86)
                                Text(L10n.t("已选 3 张对比", "3 Photos Selected"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .background(Color.black.opacity(0.94))
            }
        }
        .frame(width: sheetWidth, height: sheetHeight)
    }

    private func compareCell(slot: Int) -> some View {
        let photoIdx = slotIndices.indices.contains(slot) ? slotIndices[slot] : 0
        let photo: PhotoItem? = group.photos.indices.contains(photoIdx) ? group.photos[photoIdx] : nil
        let localZoom = individualZooms[slot] ?? 1.0
        let effectiveZoom = max(1.0, min(6.0, globalZoomScale * localZoom))
        let localPan = individualPans[slot] ?? .zero
        let totalPan = CGSize(
            width: globalPanOffset.width + localPan.width,
            height: globalPanOffset.height + localPan.height
        )

        return VStack(spacing: 0) {
            // Cell Header Bar
            HStack(spacing: 6) {
                let currentLabel: String = {
                    guard let photo else { return "—" }
                    let bestTag = group.recommendedBestID == photo.id ? " ★" : ""
                    return "#\(photoIdx + 1) \(photo.filename)\(bestTag)"
                }()

                NeatDropdownButton(
                    title: currentLabel,
                    compact: true,
                    maxTitleWidth: isFourGrid ? 190 : 250
                ) {
                    ForEach(Array(group.photos.enumerated()), id: \.offset) { idx, item in
                        let bestTag = group.recommendedBestID == item.id ? " ★" : ""
                        Button {
                            slotIndices[slot] = idx
                        } label: {
                            Label(
                                "#\(idx + 1) \(item.filename)\(bestTag)",
                                systemImage: idx == photoIdx ? "circle.inset.filled" : "circle"
                            )
                        }
                    }
                }

                // Per-photo independent zoom controls
                HStack(spacing: 3) {
                    Button {
                        withAnimation(NeatTheme.snappySpring) {
                            let next = max(1.0, localZoom - 0.5)
                            individualZooms[slot] = next
                            if next == 1.0 && globalZoomScale == 1.0 {
                                individualPans[slot] = .zero
                                individualDragStarts[slot] = .zero
                            }
                        }
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .disabled(localZoom <= 1.0)

                    Text(String(format: "%.1f×", effectiveZoom))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(localZoom > 1.0 ? NeatTheme.accent(for: .photoCleaner) : .secondary)
                        .frame(width: 32)
                        .onTapGesture {
                            withAnimation(NeatTheme.snappySpring) {
                                individualZooms[slot] = 1.0
                                individualPans[slot] = .zero
                                individualDragStarts[slot] = .zero
                            }
                        }
                        .help(L10n.t("点击重置此图独立缩放", "Reset this photo's zoom"))

                    Button {
                        withAnimation(NeatTheme.snappySpring) {
                            individualZooms[slot] = min(5.0, localZoom + 0.5)
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .disabled(localZoom >= 5.0)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.07), in: Capsule())

                Spacer(minLength: 4)

                if let photo {
                    let marked = selectedDeletionIDs.contains(photo.id)
                    Button {
                        onToggleDeletion(photo.id)
                    } label: {
                        Label(
                            marked ? L10n.t("保留", "Keep") : L10n.t("待清理", "Mark Delete"),
                            systemImage: marked ? "checkmark.circle.fill" : "trash"
                        )
                        .foregroundStyle(marked ? NeatTheme.brandEmerald : NeatTheme.brandCoral)
                    }
                    .buttonStyle(NeatSecondaryButtonStyle(compact: true))

                    Button(L10n.t("仅留此张", "Keep Only")) {
                        onKeepOnly(photo.id)
                        dismiss()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.regularMaterial)
            .zIndex(5)

            // Image Stage
            GeometryReader { geo in
                ZStack {
                    Color.black
                    if let img = slotImages[slot] {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .scaleEffect(effectiveZoom)
                            .offset(totalPan)
                            .frame(width: geo.size.width, height: geo.size.height)
                    } else {
                        ProgressView()
                            .tint(.white)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    withAnimation(NeatTheme.snappySpring) {
                        if localZoom > 1.05 {
                            individualZooms[slot] = 1.0
                            individualPans[slot] = .zero
                            individualDragStarts[slot] = .zero
                        } else {
                            individualZooms[slot] = 2.5
                        }
                    }
                }
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            guard effectiveZoom > 1.0 else { return }
                            let start = individualDragStarts[slot] ?? .zero
                            individualPans[slot] = CGSize(
                                width: start.width + value.translation.width,
                                height: start.height + value.translation.height
                            )
                        }
                        .onEnded { _ in
                            individualDragStarts[slot] = individualPans[slot] ?? .zero
                        }
                )
            }
            .clipped()
            .contentShape(Rectangle())
        }
        .task(id: "\(slot)-\(photo?.id ?? "")") {
            slotImages[slot] = nil
            guard let photo else { return }
            var cg = await loader.loadCGImage(for: photo, maxPixelDimension: 1800, allowNetwork: true)
            if cg == nil {
                cg = await loader.loadCGImage(for: photo, maxPixelDimension: 900, allowNetwork: true)
            }
            if let cg {
                slotImages[slot] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
    }
}
