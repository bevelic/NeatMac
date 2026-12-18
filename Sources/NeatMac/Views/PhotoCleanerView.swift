import AppKit
import NeatMacCore
import SwiftUI

struct PhotoCleanerView: View {
    @Bindable var state: AppState
    @State private var inspectingPhoto: PhotoItem?
    @State private var filterUnanalyzedOnly = false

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

            if let err = state.photoErrorMessage {
                errorBanner(err)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }

            if state.isAnalyzingPhotosWithAI, let progress = state.photoScanProgress {
                aiProgressBanner(progress)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }

            mainBody

            bottomDock
        }
        .sheet(isPresented: $state.showPhotoAISettingsSheet) {
            PhotoAISettingsSheet(state: state)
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
        .alert(
            "移至系统照片「最近删除」",
            isPresented: $state.showPhotoLibraryDeleteConfirm
        ) {
            Button("取消", role: .cancel) {
                state.pendingPhotoLibraryDeletionIDs = []
            }
            Button("确认移至最近删除", role: .destructive) {
                Task { await state.confirmPhotoLibraryDeletion() }
            }
        } message: {
            Text("即将把 \(state.pendingPhotoLibraryDeletionIDs.count) 张照片（约 \(ByteFormat.string(from: state.selectedPhotoDeletionSize))）移至 Apple 照片「最近删除」。照片会保留 30 天并同步至 iCloud，期间随时可恢复。")
        }
        .onAppear {
            state.refreshPhotoLibraryAuthStatus()
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(gradient)
                    .frame(width: 42, height: 42)
                    .shadow(color: accent.opacity(0.32), radius: 8, y: 3)
                Image(systemName: "photo.stack.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("AI 智能照片清理")
                    .font(.title2.bold())
                Text("先用 Apple Vision 本地极速分组相似照片，再由自定义视觉大模型深度对比表情、闭眼与清晰度挑出最佳。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if state.hasScannedPhotos {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(ByteFormat.string(from: state.totalPhotoReclaimableSize))
                        .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(gradient)
                        .contentTransition(.numericText())
                    Text("共 \(state.totalScannedPhotoCount) 张 · \(state.similarPhotoGroups.count) 组相似 · AI 已析 \(state.analyzedPhotoGroupCount) 组")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.trailing, 4)
            }

            Button {
                state.showPhotoAISettingsSheet = true
            } label: {
                Label(state.activePhotoAIProfile?.name ?? "大模型设置", systemImage: "slider.horizontal.3")
                    .lineLimit(1)
            }
            .buttonStyle(NeatSecondaryButtonStyle())
            .help("配置 OpenAI / Gemini / Claude / 通义千问 / Ollama 等视觉大模型")

            if !state.similarPhotoGroups.isEmpty {
                Button {
                    Task { await state.analyzeAllPhotoGroupsWithAI(forceReanalyze: false) }
                } label: {
                    Label(
                        state.isAnalyzingPhotosWithAI ? "AI 分析中…" : "AI 一键挑最佳",
                        systemImage: "sparkles"
                    )
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.brandGradient))
                .disabled(state.isAnalyzingPhotosWithAI || state.isScanningPhotos)
            }

            Button {
                Task { await state.scanSimilarPhotos() }
            } label: {
                Label(state.hasScannedPhotos ? "重新扫描" : "开始扫描", systemImage: "magnifyingglass")
            }
            .buttonStyle(NeatPrimaryButtonStyle(gradient: gradient))
            .disabled(state.isScanningPhotos || state.isAnalyzingPhotosWithAI)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    // MARK: - Controls Bar

    private var controlsBar: some View {
        HStack(spacing: 10) {
            // Source Switcher
            Picker("照片来源", selection: $state.photoSourceType) {
                ForEach(PhotoSourceType.allCases) { source in
                    Label(source.shortTitle, systemImage: source.systemImage).tag(source)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)
            .disabled(state.isScanningPhotos || state.isAnalyzingPhotosWithAI)

            if state.photoSourceType == .localFolder {
                Button {
                    chooseFolder()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(accent)
                        Text(folderTitle)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(NeatSecondaryButtonStyle())
                .disabled(state.isScanningPhotos)
            } else {
                NeatBadgePill(
                    text: "iCloud 图库 · \(state.photoLibraryAuthStatus.title)",
                    color: state.photoLibraryAuthStatus.canReadPhotos ? NeatTheme.brandEmerald : NeatTheme.brandAmber,
                    icon: state.photoLibraryAuthStatus.canReadPhotos ? "icloud.fill" : "lock.fill"
                )
            }

            Picker("相似度", selection: $state.photoScanOptions.similarityPreset) {
                ForEach(PhotoSimilarityPreset.allCases) { preset in
                    Text("相似度：\(preset.shortTitle)").tag(preset)
                }
            }
            .labelsHidden()
            .frame(width: 118)
            .disabled(state.isScanningPhotos)

            Picker("时间窗口", selection: $state.photoScanOptions.timeWindow) {
                ForEach(PhotoTimeWindowOption.allCases) { window in
                    Text(window.title).tag(window)
                }
            }
            .labelsHidden()
            .frame(width: 102)
            .disabled(state.isScanningPhotos)

            Spacer()

            if !state.similarPhotoGroups.isEmpty {
                Toggle("仅看未分析", isOn: $filterUnanalyzedOnly)
                    .toggleStyle(.checkbox)
                    .font(.caption)

                Menu {
                    Button("按 AI 推荐勾选其余待删照片") {
                        state.applyPhotoRecommendations(aiOnly: true)
                    }
                    Button("按 AI + 本地清晰度勾选全部相似组") {
                        state.applyPhotoRecommendations(aiOnly: false)
                    }
                    Divider()
                    Button("强制用当前模型重新分析全部组") {
                        Task { await state.analyzeAllPhotoGroupsWithAI(forceReanalyze: true) }
                    }
                    Divider()
                    Button("清空全部勾选") {
                        state.selectedPhotoIDsForDeletion.removeAll()
                    }
                } label: {
                    Label("智能勾选", systemImage: "wand.and.stars")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Button {
                state.clearPhotoAICache()
            } label: {
                Label("清缓存", systemImage: "trash")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(NeatSecondaryButtonStyle())
            .disabled(state.isAnalyzingPhotosWithAI)
            .help("清空本地 AI 选片分析缓存，下次分析将重新请求大模型")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    // MARK: - Banners

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(NeatTheme.brandCoral)
            Text(message)
                .font(.caption)
                .lineLimit(2)
            Spacer()
            if state.photoSourceType == .photoLibrary && !state.photoLibraryAuthStatus.canReadPhotos {
                Button("打开系统设置") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(NeatSecondaryButtonStyle())
            }
            NeatIconActionButton(systemImage: "xmark", helpText: "关闭", tint: .secondary) {
                state.photoErrorMessage = nil
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(NeatTheme.brandCoral.opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(NeatTheme.brandCoral.opacity(0.32), lineWidth: 1)
        )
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
        } else if state.similarPhotoGroups.isEmpty {
            NeatEmptyStateView(
                icon: "checkmark.seal.fill",
                title: "未发现相似照片组",
                subtitle: "已扫描 \(state.totalScannedPhotoCount) 张照片。你可以尝试将「相似度」调为「宽松」或扩大「时间窗口」后重新扫描。",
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
                .frame(width: 280)

                // Right: Group Comparison Workspace
                if let activeGroup = state.selectedPhotoGroup {
                    groupDetailPane(activeGroup)
                } else {
                    Text("请在左侧选择一组相似照片")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }

    // MARK: - Group Detail Comparison Pane

    private func groupDetailPane(_ group: SimilarPhotoGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Group header + AI summary
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text("\(group.photos.count) 张相似照片")
                        .font(.headline)
                    Text("·")
                        .foregroundStyle(.quaternary)
                    Text(Self.dateFormatter.string(from: group.captureDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    NeatBadgePill(text: "可省 \(ByteFormat.string(from: group.reclaimableBytes))", color: accent)

                    Spacer()

                    Button {
                        Task { await state.analyzeSinglePhotoGroup(group, forceReanalyze: true) }
                    } label: {
                        HStack(spacing: 5) {
                            if state.analyzingSinglePhotoGroupID == group.id {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text(group.aiResult == nil ? "AI 分析此组" : "重新分析此组")
                        }
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                }
            } else {
                DeletionModeBar(mode: $state.deletionMode)
            }

            Spacer()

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
                    // Bottom-right zoom & cloud indicator
                    HStack {
                        if photo.isCloudAsset {
                            Label("iCloud", systemImage: "icloud")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.ultraThinMaterial, in: Capsule())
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
                        .help("放大查看表情细节")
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
