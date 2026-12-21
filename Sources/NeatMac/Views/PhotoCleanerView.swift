import AppKit
import NeatMacCore
import SwiftUI

struct PhotoCleanerView: View {
    @Bindable var state: AppState
    @State private var inspectingPhoto: PhotoItem?
    @State private var sideBySideGroup: SimilarPhotoGroup?
    @State private var filterUnanalyzedOnly = false
    @State private var showIgnoredPhotosSheet = false
    @State private var isErrorBannerHovered = false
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
        .sheet(isPresented: $showIgnoredPhotosSheet) {
            IgnoredPhotosManagerSheet(state: state)
        }
        .sheet(item: $inspectingPhoto) { photo in
            PhotoLightboxSheet(
                photo: photo,
                group: state.selectedPhotoGroup,
                loader: state.photoCleanerEngine.imageLoader,
                isMarkedForDeletion: state.selectedPhotoIDsForDeletion.contains(photo.id),
                onToggleDeletion: {
                    togglePhotoSelection(photo.id)
                },
                onKeepOnlyThis: {
                    if let group = state.selectedPhotoGroup {
                        state.keepOnlyPhoto(photo.id, in: group)
                    }
                }
            )
        }
        .sheet(item: $sideBySideGroup) { group in
            PhotoSideBySideSheet(
                group: group,
                loader: state.photoCleanerEngine.imageLoader,
                selectedDeletionIDs: state.selectedPhotoIDsForDeletion,
                onToggleDeletion: { id in togglePhotoSelection(id) },
                onKeepOnly: { id in state.keepOnlyPhoto(id, in: group) }
            )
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
                    Text("Apple Vision 本地极速分组 + 自定义视觉大模型挑出最佳。")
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
                    maxTitleWidth: 190,
                    helpText: L10n.t("快速切换已配置的视觉大模型，或打开模型配置页面", "Switch configured vision models or open model settings")
                ) {
                    if state.photoAIProfiles.isEmpty {
                        Text(L10n.t("尚未配置识图模型", "No vision models configured"))
                            .foregroundStyle(.secondary)
                    } else {
                        Section(L10n.t("切换已配置模型", "Switch Configured Model")) {
                            ForEach(state.photoAIProfiles) { profile in
                                let isActive = profile.id == state.activePhotoAIProfile?.id
                                Button {
                                    state.setActivePhotoAIProfile(profile.id)
                                    state.statusMessage = "已切换识图模型为「\(profile.name)」"
                                } label: {
                                    HStack {
                                        Text("\(profile.name) · \(profile.model)")
                                        if isActive {
                                            Spacer()
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Divider()

                    Button {
                        state.showPhotoAISettingsSheet = true
                    } label: {
                        Label(L10n.t("配置模型…", "Configure Models…"), systemImage: "slider.horizontal.3")
                    }
                }

                if !state.similarPhotoGroups.isEmpty {
                    Button {
                        state.prepareAIBatchAnalysis(forceReanalyze: false)
                    } label: {
                        Label(
                            state.isAnalyzingPhotosWithAI ? L10n.t("AI 分析中…", "Analyzing…") : L10n.t("AI 挑最佳", "AI Pick"),
                            systemImage: "sparkles"
                        )
                        .lineLimit(1)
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
                // Source Switcher
                Picker("照片来源", selection: $state.photoSourceType) {
                    ForEach(PhotoSourceType.allCases) { source in
                        Label(source.shortTitle, systemImage: source.systemImage).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize(horizontal: true, vertical: false)
                .disabled(state.isScanningPhotos || state.isAnalyzingPhotosWithAI)

                if state.photoSourceType == .localFolder {
                    QuickFolderMenuButton(
                        currentURL: state.photoLocalFolderURL,
                        accent: accent,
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
                            HStack {
                                Text(L10n.t("全部照片", "All Photos"))
                                if state.photoScanOptions.albumIdentifier == nil {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        if !state.photoAlbums.isEmpty {
                            Divider()
                            ForEach(state.photoAlbums) { album in
                                Button {
                                    state.photoScanOptions.albumIdentifier = album.id
                                } label: {
                                    HStack {
                                        Text("\(album.title) (\(album.assetCount))")
                                        if state.photoScanOptions.albumIdentifier == album.id {
                                            Spacer()
                                            Image(systemName: "checkmark")
                                        }
                                    }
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
                            HStack {
                                Text(range.title)
                                if state.photoScanOptions.dateRange == range {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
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
                            HStack {
                                Text("\(L10n.t("相似度：", "Sim: "))\(preset.shortTitle)")
                                if state.photoScanOptions.similarityPreset == preset {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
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
                            HStack {
                                Text(window.title)
                                if state.photoScanOptions.timeWindow == window {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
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

                Button {
                    showIgnoredPhotosSheet = true
                } label: {
                    let count = state.ignoredPhotoGroups.count + state.ignoredPhotoItems.count
                    Label(count > 0 ? "已忽略 (\(count))" : "已忽略", systemImage: "eye.slash")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .help("查看或恢复已标记为「不再提示」的照片组")

                Button {
                    state.clearPhotoAICache()
                } label: {
                    Label("清缓存", systemImage: "trash")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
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
        } else if !state.hasScannedPhotos {
            NeatEmptyStateView(
                icon: "photo.stack.fill",
                title: "智能识别相似照片，大模型帮你挑出最佳表情",
                subtitle: "支持 Apple 系统照片图库（含 iCloud 照片，按需加载预览图，不下载原图）与本地文件夹。先由本机 Apple Vision 极速分组，再由你配置的视觉大模型对比挑选。",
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
                    } else if state.activePhotoTab != .similar {
                        let items = flatItems(for: state.activePhotoTab)
                        if !items.isEmpty {
                            Button(L10n.t("全选当前分类", "Select All")) {
                                for item in items { state.selectedPhotoIDsForDeletion.insert(item.id) }
                            }
                            .buttonStyle(NeatSecondaryButtonStyle())

                            Button(L10n.t("取消当前分类勾选", "Deselect Category")) {
                                for item in items { state.selectedPhotoIDsForDeletion.remove(item.id) }
                            }
                            .buttonStyle(NeatSecondaryButtonStyle())
                        }
                    }
                }
                .padding(.horizontal, 20)

                if state.activePhotoTab == .similar {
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
                        Button {
                            sideBySideGroup = group
                        } label: {
                            Label(L10n.t("并排对比", "Compare"), systemImage: "rectangle.split.2x1.fill")
                                .lineLimit(1)
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                        .fixedSize(horizontal: true, vertical: false)
                        .keyboardShortcut("c", modifiers: [])
                        .help(L10n.t("左右双图同步缩放对比表情细节 (快捷键 C)", "Compare two photos side-by-side with synced zoom (C)"))
                    }

                    if let recID = group.recommendedBestID {
                        Button {
                            state.keepOnlyPhoto(recID, in: group)
                        } label: {
                            Label(L10n.t("仅留最佳", "Keep Best"), systemImage: "checkmark.circle")
                                .lineLimit(1)
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                        .fixedSize(horizontal: true, vertical: false)
                        .keyboardShortcut("k", modifiers: [])
                        .help(L10n.t("保留本组推荐最佳，勾选其余待删 (快捷键 K)", "Keep recommended best and select others (K)"))
                    }

                    Button {
                        withAnimation(NeatTheme.snappySpring) {
                            state.ignorePhotoGroupPermanently(group)
                        }
                    } label: {
                        Label(L10n.t("不再提示", "Ignore Group"), systemImage: "checkmark.shield")
                            .lineLimit(1)
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)
                    .help(L10n.t("本组照片全部保留且下次不再扫描提示；若勾选删除部分并保留多张，清理后也会自动不再提示", "Keep all photos in this group and hide from future scans; partially deleted groups also auto-ignore kept photos"))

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
                        }
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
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
                    Text("提示：当前已按本机清晰度与分辨率给出参考最佳；点击「AI 分析此组」或顶部「AI 一键挑最佳」可让大模型精细对比人物表情。")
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

                        PhotoComparisonCard(
                            index: idx + 1,
                            photo: photo,
                            isMarkedForDeletion: isMarkedDelete,
                            isAIBest: isAIBest,
                            isLocalBest: isLocalBest,
                            evaluation: eval,
                            loader: state.photoCleanerEngine.imageLoader,
                            accent: accent,
                            onToggleDeletion: {
                                togglePhotoSelection(photo.id)
                            },
                            onKeepOnlyThis: {
                                state.keepOnlyPhoto(photo.id, in: group)
                            },
                            onInspect: {
                                inspectingPhoto = photo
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
        }
    }

    private func flatItems(for tab: PhotoCleanupTab) -> [PhotoItem] {
        switch tab {
        case .similar: return []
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
                            onToggleDeletion: {
                                togglePhotoSelection(item.id)
                            },
                            onKeepOnlyThis: {
                                state.selectedPhotoIDsForDeletion.remove(item.id)
                            },
                            onInspect: {
                                inspectingPhoto = item
                            }
                        )
                    }
                }
                .padding(2)
            }
        }
    }

    // MARK: - Helpers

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
    let evaluation: PhotoEvaluationItem?
    let loader: PhotoImageLoader
    let accent: Color
    let onToggleDeletion: () -> Void
    let onKeepOnlyThis: () -> Void
    let onInspect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Thumbnail with overlay badges
            AsyncPhotoThumbnailView(photo: photo, maxDimension: 480, loader: loader)
                .frame(maxWidth: .infinity)
                .frame(height: 185)
                .background(Color.black.opacity(0.08))
                .opacity(isMarkedForDeletion ? 0.65 : 1.0)
                .overlay(alignment: .top) {
                    // Top badges
                    HStack(spacing: 6) {
                        Text("#\(index)")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(.ultraThinMaterial, in: Capsule())

                        if isAIBest {
                            Label("AI 最佳", systemImage: "sparkles")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(NeatTheme.brandEmerald, in: Capsule())
                        } else if isLocalBest {
                            Label("清晰度优先", systemImage: "camera.aperture")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(NeatTheme.brandBlue, in: Capsule())
                        }

                        Spacer(minLength: 4)

                        if let score = evaluation?.score {
                            Text("\(Int(score.rounded())) 分")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(score >= 80 ? NeatTheme.brandEmerald : (score >= 60 ? NeatTheme.brandAmber : NeatTheme.brandCoral), in: Capsule())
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
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption2.weight(.semibold))
                                .padding(6)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help(L10n.t("放大查看表情细节", "Inspect full resolution"))
                    }
                    .padding(8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onTapGesture(perform: onInspect)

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
                    NeatIconActionButton(systemImage: "magnifyingglass", helpText: "在 Finder 中显示", tint: .secondary) {
                        RunningAppController.revealInFinder(url)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neatCard(
            cornerRadius: 14,
            isHighlighted: isAIBest || isMarkedForDeletion,
            accent: isMarkedForDeletion ? NeatTheme.brandCoral : NeatTheme.brandEmerald
        )
    }
}

// MARK: - Async Thumbnail Renderer

private struct AsyncPhotoThumbnailView: View {
    let photo: PhotoItem
    let maxDimension: Int
    let loader: PhotoImageLoader

    @State private var image: NSImage?
    @State private var isLoading = false

    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.05))
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else if isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "photo")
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

// MARK: - High-Res Expression Inspection Lightbox

private struct PhotoLightboxSheet: View {
    let photo: PhotoItem
    let group: SimilarPhotoGroup?
    let loader: PhotoImageLoader
    let isMarkedForDeletion: Bool
    let onToggleDeletion: () -> Void
    let onKeepOnlyThis: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(photo.filename)
                        .font(.headline)
                    Text("\(photo.resolutionText) · \(ByteFormat.string(from: photo.fileSize))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(isMarkedForDeletion ? "取消待清理（改为保留）" : "标记为待清理") {
                    onToggleDeletion()
                    dismiss()
                }
                .buttonStyle(NeatSecondaryButtonStyle())

                Button("本组仅保留此张") {
                    onKeepOnlyThis()
                    dismiss()
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .photoCleaner)))

                Button("关闭") { dismiss() }
                    .buttonStyle(NeatSecondaryButtonStyle())
            }
            .padding(16)

            Divider()

            ZStack {
                Color.black.opacity(0.92)
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(16)
                } else {
                    ProgressView("正在加载高清预览图…")
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 900, height: 680)
        .task(id: photo.id) {
            let targetDim = photo.isCloudAsset ? 1800 : 0
            if let cg = await loader.loadCGImage(for: photo, maxPixelDimension: targetDim, allowNetwork: true) {
                image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
    }
}

// MARK: - Side-by-Side Synchronized Zoom Comparison Sheet

private struct PhotoSideBySideSheet: View {
    let group: SimilarPhotoGroup
    let loader: PhotoImageLoader
    let selectedDeletionIDs: Set<String>
    let onToggleDeletion: (String) -> Void
    let onKeepOnly: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var leftIndex: Int
    @State private var rightIndex: Int
    @State private var leftImage: NSImage?
    @State private var rightImage: NSImage?
    @State private var zoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero

    init(
        group: SimilarPhotoGroup,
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

        if let bestID = group.recommendedBestID,
           let bestIdx = group.photos.firstIndex(where: { $0.id == bestID }) {
            self._leftIndex = State(initialValue: bestIdx)
            self._rightIndex = State(initialValue: (bestIdx == 0 && group.photos.count > 1) ? 1 : 0)
        } else {
            self._leftIndex = State(initialValue: 0)
            self._rightIndex = State(initialValue: min(1, max(0, group.photos.count - 1)))
        }
    }

    private var leftPhoto: PhotoItem? {
        guard group.photos.indices.contains(leftIndex) else { return nil }
        return group.photos[leftIndex]
    }

    private var rightPhoto: PhotoItem? {
        guard group.photos.indices.contains(rightIndex) else { return nil }
        return group.photos[rightIndex]
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Controls
            HStack(spacing: 12) {
                Label(L10n.t("双图同步缩放对比", "Side-by-Side Synced Compare"), systemImage: "rectangle.split.2x1.fill")
                    .font(.headline)

                Spacer()

                HStack(spacing: 8) {
                    Text(L10n.t("同步缩放", "Sync Zoom"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $zoomScale, in: 1.0...4.0, step: 0.25)
                        .frame(width: 140)
                    Text(String(format: "%.1f×", zoomScale))
                        .font(.caption.monospacedDigit())
                        .frame(width: 34)
                    if zoomScale > 1.0 || panOffset != .zero {
                        Button(L10n.t("重置", "Reset")) {
                            withAnimation(NeatTheme.snappySpring) {
                                zoomScale = 1.0
                                panOffset = .zero
                                dragStartOffset = .zero
                            }
                        }
                        .buttonStyle(NeatSecondaryButtonStyle())
                    }
                }

                Button(L10n.t("关闭", "Close")) { dismiss() }
                    .buttonStyle(NeatSecondaryButtonStyle())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .zIndex(10)

            Divider()

            // Split Panes
            HStack(spacing: 2) {
                comparePane(
                    selection: $leftIndex,
                    image: leftImage,
                    photo: leftPhoto,
                    sideLabel: L10n.t("左图", "Left")
                )
                comparePane(
                    selection: $rightIndex,
                    image: rightImage,
                    photo: rightPhoto,
                    sideLabel: L10n.t("右图", "Right")
                )
            }
            .background(Color.black.opacity(0.92))
        }
        .frame(width: 1080, height: 720)
        .task(id: leftPhoto?.id) {
            leftImage = nil
            guard let photo = leftPhoto else { return }
            var cg = await loader.loadCGImage(for: photo, maxPixelDimension: 1600, allowNetwork: true)
            if cg == nil {
                cg = await loader.loadCGImage(for: photo, maxPixelDimension: 800, allowNetwork: true)
            }
            if let cg {
                leftImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
        .task(id: rightPhoto?.id) {
            rightImage = nil
            guard let photo = rightPhoto else { return }
            var cg = await loader.loadCGImage(for: photo, maxPixelDimension: 1600, allowNetwork: true)
            if cg == nil {
                cg = await loader.loadCGImage(for: photo, maxPixelDimension: 800, allowNetwork: true)
            }
            if let cg {
                rightImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
    }

    private func comparePane(
        selection: Binding<Int>,
        image: NSImage?,
        photo: PhotoItem?,
        sideLabel: String
    ) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker(sideLabel, selection: selection) {
                    ForEach(Array(group.photos.enumerated()), id: \.offset) { idx, item in
                        let bestTag = group.recommendedBestID == item.id ? " ★" : ""
                        Text("#\(idx + 1) \(item.filename)\(bestTag)").tag(idx)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 260)

                Spacer()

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
                    .buttonStyle(NeatSecondaryButtonStyle())

                    Button(L10n.t("仅留此张", "Keep Only")) {
                        onKeepOnly(photo.id)
                        dismiss()
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .photoCleaner)))
                }
            }
            .padding(10)
            .background(.regularMaterial)
            .zIndex(5)

            GeometryReader { geo in
                ZStack {
                    Color.black
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .scaleEffect(zoomScale)
                            .offset(panOffset)
                            .frame(width: geo.size.width, height: geo.size.height)
                    } else {
                        ProgressView()
                            .tint(.white)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            guard zoomScale > 1.0 else { return }
                            panOffset = CGSize(
                                width: dragStartOffset.width + value.translation.width,
                                height: dragStartOffset.height + value.translation.height
                            )
                        }
                        .onEnded { _ in
                            dragStartOffset = panOffset
                        }
                )
            }
            .clipped()
            .contentShape(Rectangle())
        }
    }
}

private struct IgnoredPhotosManagerSheet: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("已人工确认保留的照片")
                        .font(.title3.bold())
                    Text("这些照片组或单张照片已标记为「不再提示」，重新扫描时将自动跳过。点击移除即可恢复扫描。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                NeatIconActionButton(systemImage: "xmark", helpText: "关闭", tint: .primary) {
                    dismiss()
                }
            }

            Divider().opacity(0.5)

            if state.ignoredPhotoGroups.isEmpty && state.ignoredPhotoItems.isEmpty {
                NeatEmptyStateView(
                    icon: "checkmark.shield",
                    title: "暂无已忽略照片",
                    subtitle: "在相似照片组点击「全留·不再提示」后，该组会记录在这里，下次扫描不再打扰。",
                    accent: NeatTheme.accent(for: .photoCleaner)
                )
                .frame(height: 240)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(state.ignoredPhotoGroups) { group in
                            HStack(spacing: 10) {
                                Image(systemName: "photo.stack.fill")
                                    .foregroundStyle(NeatTheme.accent(for: .photoCleaner))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.displayTitle)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Text("\(group.photoIDs.count) 张相似组 · 确认于 \(Self.dateFormatter.string(from: group.createdAt))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("恢复扫描") {
                                    withAnimation(NeatTheme.snappySpring) {
                                        state.restoreIgnoredPhotoGroup(id: group.id)
                                    }
                                }
                                .buttonStyle(NeatSecondaryButtonStyle())
                            }
                            .padding(10)
                            .neatCard(cornerRadius: 10)
                        }

                        ForEach(state.ignoredPhotoItems) { item in
                            HStack(spacing: 10) {
                                Image(systemName: "photo")
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Text("单张忽略 · 确认于 \(Self.dateFormatter.string(from: item.createdAt))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("恢复扫描") {
                                    withAnimation(NeatTheme.snappySpring) {
                                        state.restoreIgnoredPhotoItem(id: item.id)
                                    }
                                }
                                .buttonStyle(NeatSecondaryButtonStyle())
                            }
                            .padding(10)
                            .neatCard(cornerRadius: 10)
                        }
                    }
                }
                .frame(height: 280)
            }

            HStack {
                if !state.ignoredPhotoGroups.isEmpty || !state.ignoredPhotoItems.isEmpty {
                    Button("清空全部忽略记录") {
                        state.clearAllIgnoredPhotos()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                }
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .photoCleaner)))
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
