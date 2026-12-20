import NeatMacCore
import SwiftUI

struct PhotoAISettingsSheet: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedProfileID: UUID?
    @State private var draftName = ""
    @State private var draftProtocol: VisionAPIProtocol = .openAICompatible
    @State private var draftBaseURL = ""
    @State private var draftModel = ""
    @State private var draftAPIKey = ""
    @State private var draftPrompt = PhotoAIProfile.defaultCustomPrompt
    @State private var draftConcurrency = 3
    @State private var draftTimeout: Double = 60
    @State private var draftThinkingEffort: PhotoAIThinkingEffort = .default

    @State private var isTesting = false
    @State private var testStatusMessage: String?
    @State private var testSucceeded = false
    @State private var statusRemainingSeconds = 5
    @State private var availableModels: [String] = []
    @State private var isFetchingModels = false
    @State private var modelFetchHint: String?
    @State private var modelFetchFailed = false
    @State private var isLoadingDraft = false
    @State private var loadedDraftProfileID: UUID?

    private let accent = NeatTheme.accent(for: .photoCleaner)

    private var detectedProvider: VisionProviderPreset {
        VisionProviderPreset.detect(baseURL: draftBaseURL, apiProtocol: draftProtocol)
    }

    private var availableProtocols: [VisionAPIProtocol] {
        var list = detectedProvider.supportedProtocols
        if !list.contains(draftProtocol) {
            list.insert(draftProtocol, at: 0)
        }
        return list
    }

    private var usesManualModelTextField: Bool {
        let lower = draftBaseURL.lowercased()
        return detectedProvider == .geminiNative
            || detectedProvider == .ollamaLocal
            || detectedProvider == .lmStudioLocal
            || draftProtocol == .gemini
            || draftProtocol == .ollamaNative
            || lower.contains("127.0.0.1")
            || lower.contains("localhost")
            || lower.contains("0.0.0.0")
    }

    private var pickerModelOptions: [String] {
        var list = availableModels.isEmpty ? detectedProvider.defaultModels : availableModels
        let trimmed = draftModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && !list.contains(trimmed) {
            list.insert(trimmed, at: 0)
        }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(NeatTheme.gradient(for: .photoCleaner))
                        .frame(width: 36, height: 36)
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("自定义视觉大模型配置")
                        .font(.headline)
                    Text("支持 OpenAI 兼容、Anthropic Claude、Google Gemini 及本地 Ollama / LM Studio")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Menu {
                    ForEach(VisionProviderPreset.allCases) { preset in
                        Button(preset.rawValue) {
                            addPreset(preset)
                        }
                    }
                } label: {
                    Label("从预设新增", systemImage: "plus.circle.fill")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button("完成") {
                    saveCurrentDraft()
                    dismiss()
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .photoCleaner)))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            HStack(spacing: 0) {
                // Left profile list
                VStack(spacing: 0) {
                    List(selection: $selectedProfileID) {
                        ForEach(state.photoAIProfiles) { profile in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(profile.name)
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                        if state.activePhotoAIProfileID == profile.id {
                                            NeatBadgePill(text: "当前使用", color: NeatTheme.brandEmerald)
                                        }
                                    }
                                    Text("\(profile.apiProtocol.shortTitle) · \(profile.model)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 4)
                            .tag(profile.id)
                            .contextMenu {
                                Button("设为当前模型") {
                                    state.setActivePhotoAIProfile(profile.id)
                                }
                                if state.photoAIProfiles.count > 1 {
                                    Button("删除配置", role: .destructive) {
                                        deleteProfile(profile.id)
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.sidebar)

                    Divider()

                    HStack {
                        Button {
                            state.clearPhotoAICache()
                        } label: {
                            Label("清空 AI 缓存 (\(state.photoCleanerEngine.cacheStore.count))", systemImage: "trash")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(10)
                }
                .frame(width: 235)

                Divider()

                // Right editor form with pinned top status banner & pinned bottom action bar
                VStack(spacing: 0) {
                    if let status = testStatusMessage {
                        HStack(spacing: 8) {
                            Image(systemName: testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(testSucceeded ? NeatTheme.brandEmerald : NeatTheme.brandCoral)
                            Text(status)
                                .font(.caption.weight(.medium))
                                .textSelection(.enabled)
                                .lineLimit(2)
                            Spacer()
                            Text("\(statusRemainingSeconds)s")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            NeatIconActionButton(systemImage: "xmark", helpText: "关闭", tint: .secondary) {
                                withAnimation(NeatTheme.snappySpring) {
                                    testStatusMessage = nil
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            (testSucceeded ? NeatTheme.brandEmerald : NeatTheme.brandCoral).opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder((testSucceeded ? NeatTheme.brandEmerald : NeatTheme.brandCoral).opacity(0.32), lineWidth: 1)
                        )
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        .padding(.bottom, 4)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .task(id: status) {
                            statusRemainingSeconds = 5
                            for remaining in stride(from: 4, through: 0, by: -1) {
                                try? await Task.sleep(for: .seconds(1))
                                if Task.isCancelled { return }
                                if remaining == 0 {
                                    withAnimation(NeatTheme.snappySpring) {
                                        if testStatusMessage == status {
                                            testStatusMessage = nil
                                        }
                                    }
                                } else {
                                    statusRemainingSeconds = remaining
                                }
                            }
                        }
                    }

                    ScrollView {
                        if let currentID = selectedProfileID {
                            VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("模型参数")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                if state.activePhotoAIProfileID != currentID {
                                    Button("设为当前使用") {
                                        saveCurrentDraft()
                                        state.setActivePhotoAIProfile(currentID)
                                    }
                                    .buttonStyle(NeatSecondaryButtonStyle())
                                }
                                if state.photoAIProfiles.count > 1 {
                                    Button(role: .destructive) {
                                        deleteProfile(currentID)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(NeatSecondaryButtonStyle())
                                    .help("删除此配置")
                                }
                            }

                            VStack(alignment: .leading, spacing: 10) {
                                fieldRow("配置名称") {
                                    TextField("例如：OpenAI GPT-4o mini", text: $draftName)
                                        .textFieldStyle(.roundedBorder)
                                }

                                fieldRow("接口协议") {
                                    Picker("接口协议", selection: $draftProtocol) {
                                        ForEach(availableProtocols) { proto in
                                            Text(proto.title).tag(proto)
                                        }
                                    }
                                    .labelsHidden()
                                }

                                fieldRow("Base URL") {
                                    TextField("https://api.openai.com/v1", text: $draftBaseURL)
                                        .textFieldStyle(.roundedBorder)
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("模型名称")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Button {
                                            fetchModels()
                                        } label: {
                                            HStack(spacing: 4) {
                                                if isFetchingModels {
                                                    ProgressView().controlSize(.mini)
                                                } else {
                                                    Image(systemName: "arrow.clockwise")
                                                        .font(.caption2.weight(.semibold))
                                                }
                                                Text(isFetchingModels ? "获取中…" : "获取模型列表")
                                            }
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(accent)
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(isFetchingModels || draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    }

                                    if usesManualModelTextField {
                                        HStack(spacing: 8) {
                                            TextField("例如：gemini-2.5-flash / qwen2.5vl:7b", text: $draftModel)
                                                .textFieldStyle(.roundedBorder)

                                            if !availableModels.isEmpty {
                                                Menu {
                                                    ForEach(availableModels, id: \.self) { modelID in
                                                        Button {
                                                            draftModel = modelID
                                                        } label: {
                                                            if modelID == draftModel {
                                                                Label(modelID, systemImage: "checkmark")
                                                            } else {
                                                                Text(modelID)
                                                            }
                                                        }
                                                    }
                                                } label: {
                                                    HStack(spacing: 4) {
                                                        Text("选择 (\(availableModels.count))")
                                                            .font(.caption.weight(.medium))
                                                        Image(systemName: "chevron.down")
                                                            .font(.caption2)
                                                    }
                                                    .padding(.horizontal, 9)
                                                    .padding(.vertical, 5)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                            .fill(Color.primary.opacity(0.06))
                                                    )
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                                                    )
                                                }
                                                .menuStyle(.borderlessButton)
                                                .fixedSize()
                                            }
                                        }
                                    } else {
                                        Picker("模型名称", selection: $draftModel) {
                                            ForEach(pickerModelOptions, id: \.self) { modelID in
                                                Text(modelID).tag(modelID)
                                            }
                                        }
                                        .labelsHidden()
                                    }

                                    if let hint = modelFetchHint {
                                        Text(hint)
                                            .font(.caption2)
                                            .foregroundStyle(modelFetchFailed ? NeatTheme.brandCoral : .secondary)
                                    }
                                }

                                fieldRow("API Key") {
                                    VStack(alignment: .leading, spacing: 4) {
                                        SecureField(
                                            draftProtocol == .ollamaNative ? "本地 Ollama 无需填写" : "sk-...（保存在软件本地配置中）",
                                            text: $draftAPIKey
                                        )
                                        .textFieldStyle(.roundedBorder)
                                        Text(draftProtocol == .ollamaNative
                                             ? "本地推理完全免费且照片不出本机，请先确保 Ollama 已拉取视觉模型（如 ollama pull qwen2.5vl:7b）。"
                                             : (state.photoScanOptions.analysisResolutionPreset == .original
                                                ? "API Key 保存在软件本地配置文件中（仅当前用户可读），当前将按原图分辨率发送给大模型。"
                                                : "API Key 保存在软件本地配置文件中（仅当前用户可读），分析时仅发送压缩后的 \(state.photoScanOptions.analysisMaxPixelDimension)px 预览图。"))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                fieldRow("送审图片分辨率") {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Picker(
                                            "送审图片分辨率",
                                            selection: Binding(
                                                get: { state.photoScanOptions.analysisResolutionPreset },
                                                set: { state.setPhotoAnalysisResolutionPreset($0) }
                                            )
                                        ) {
                                            ForEach(PhotoAnalysisResolutionPreset.allCases) { preset in
                                                Text(preset.shortTitle).tag(preset)
                                            }
                                        }
                                        .pickerStyle(.segmented)
                                        .labelsHidden()

                                        Text(state.photoScanOptions.analysisResolutionPreset.detail)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                fieldRow("思考深度（Thinking Effort）") {
                                    Picker("思考深度", selection: $draftThinkingEffort) {
                                        ForEach(PhotoAIThinkingEffort.allCases) { effort in
                                            Text(effort.title).tag(effort)
                                        }
                                    }
                                    .labelsHidden()
                                }

                                HStack(spacing: 12) {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("并发分组数")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                            Text("同时请求 AI 的组数")
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                        Spacer(minLength: 8)
                                        Text("\(draftConcurrency) 组")
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.primary)
                                        Stepper("", value: $draftConcurrency, in: 1...6)
                                            .labelsHidden()
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(Color.primary.opacity(0.04))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                                    )

                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("单组超时")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                            Text("每组等待响应上限")
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                        Spacer(minLength: 8)
                                        Text("\(Int(draftTimeout)) 秒")
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.primary)
                                        Stepper("", value: $draftTimeout, in: 20...300, step: 10)
                                            .labelsHidden()
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(Color.primary.opacity(0.04))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                                    )
                                }

                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("选片偏好提示词（Prompt）")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Button("恢复默认") {
                                            draftPrompt = PhotoAIProfile.defaultCustomPrompt
                                        }
                                        .buttonStyle(.plain)
                                        .font(.caption2)
                                        .foregroundStyle(accent)
                                    }
                                    TextEditor(text: $draftPrompt)
                                        .font(.caption)
                                        .frame(height: 82)
                                        .padding(6)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(Color.primary.opacity(0.04))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                                        )
                                }
                            }
                        }
                        .padding(20)
                        } else {
                            Text("请在左侧选择或新增一个视觉大模型配置")
                                .foregroundStyle(.secondary)
                                .padding(40)
                        }
                    }

                    if selectedProfileID != nil {
                        Divider()
                        HStack(spacing: 10) {
                            Button {
                                saveCurrentDraft()
                                runConnectionTest()
                            } label: {
                                HStack(spacing: 6) {
                                    if isTesting {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: "bolt.horizontal.circle.fill")
                                    }
                                    Text(isTesting ? "测试中…" : "测试连接")
                                }
                            }
                            .buttonStyle(NeatSecondaryButtonStyle())
                            .disabled(isTesting)

                            Button("保存配置") {
                                saveCurrentDraft()
                                testSucceeded = true
                                testStatusMessage = "已保存「\(draftName)」配置"
                            }
                            .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .photoCleaner)))

                            Spacer()
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                    }
                }
                .animation(NeatTheme.snappySpring, value: testStatusMessage)
            }
        }
        .frame(width: 780, height: 670)
        .onAppear {
            let initialID = state.activePhotoAIProfileID ?? state.photoAIProfiles.first?.id
            selectedProfileID = initialID
            if let id = initialID {
                loadDraft(for: id)
            }
        }
        .onChange(of: selectedProfileID) { oldID, newID in
            if let oldID {
                saveDraft(for: oldID)
            }
            testStatusMessage = nil
            availableModels = []
            modelFetchHint = nil
            modelFetchFailed = false
            if let newID {
                loadDraft(for: newID)
            }
        }
        .onChange(of: draftProtocol) { _, newProtocol in
            guard !isLoadingDraft else { return }
            let provider = VisionProviderPreset.detect(baseURL: draftBaseURL, apiProtocol: newProtocol)
            if let mappedURL = provider.baseURL(for: newProtocol, currentURL: draftBaseURL) {
                draftBaseURL = mappedURL
            }
            availableModels = []
            modelFetchHint = nil
            modelFetchFailed = false
        }
    }

    private func fieldRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func loadDraft(for id: UUID) {
        guard let profile = state.photoAIProfiles.first(where: { $0.id == id }) else { return }
        isLoadingDraft = true
        loadedDraftProfileID = id
        draftName = profile.name
        draftProtocol = profile.apiProtocol
        draftBaseURL = profile.baseURL
        draftModel = profile.model
        draftPrompt = profile.customPrompt
        draftConcurrency = profile.maxConcurrency
        draftTimeout = profile.timeoutSeconds
        draftThinkingEffort = profile.thinkingEffort
        draftAPIKey = state.photoAIAPIKey(for: id)
        DispatchQueue.main.async {
            isLoadingDraft = false
        }
    }

    private func saveCurrentDraft() {
        guard let id = selectedProfileID else { return }
        saveDraft(for: id)
    }

    private func saveDraft(for id: UUID) {
        guard loadedDraftProfileID == id,
              state.photoAIProfiles.contains(where: { $0.id == id }) else { return }
        let updated = PhotoAIProfile(
            id: id,
            name: draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名模型" : draftName.trimmingCharacters(in: .whitespacesAndNewlines),
            apiProtocol: draftProtocol,
            baseURL: draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            model: draftModel.trimmingCharacters(in: .whitespacesAndNewlines),
            customPrompt: draftPrompt,
            maxConcurrency: draftConcurrency,
            timeoutSeconds: draftTimeout,
            thinkingEffort: draftThinkingEffort
        )
        state.savePhotoAIProfile(updated, apiKey: draftAPIKey)
    }

    private func addPreset(_ preset: VisionProviderPreset) {
        saveCurrentDraft()
        let newProfile = preset.makeProfile()
        state.savePhotoAIProfile(newProfile, apiKey: "")
        state.setActivePhotoAIProfile(newProfile.id)
        loadDraft(for: newProfile.id)
        selectedProfileID = newProfile.id
    }

    private func deleteProfile(_ id: UUID) {
        if loadedDraftProfileID == id {
            loadedDraftProfileID = nil
        }
        state.deletePhotoAIProfile(id: id)
        let nextID = state.photoAIProfiles.first?.id
        if let nextID {
            loadDraft(for: nextID)
        }
        selectedProfileID = nextID
    }

    private func runConnectionTest() {
        guard let id = selectedProfileID else { return }
        let profile = PhotoAIProfile(
            id: id,
            name: draftName,
            apiProtocol: draftProtocol,
            baseURL: draftBaseURL,
            model: draftModel,
            customPrompt: draftPrompt,
            maxConcurrency: draftConcurrency,
            timeoutSeconds: draftTimeout,
            thinkingEffort: draftThinkingEffort
        )
        let key = draftAPIKey
        isTesting = true
        testStatusMessage = nil

        Task {
            do {
                let message = try await state.testPhotoAIProfile(profile, apiKey: key)
                testSucceeded = true
                testStatusMessage = message
            } catch {
                testSucceeded = false
                testStatusMessage = error.localizedDescription
            }
            isTesting = false
        }
    }

    private func fetchModels() {
        guard let id = selectedProfileID else { return }
        let profile = PhotoAIProfile(
            id: id,
            name: draftName,
            apiProtocol: draftProtocol,
            baseURL: draftBaseURL,
            model: draftModel,
            customPrompt: draftPrompt,
            maxConcurrency: draftConcurrency,
            timeoutSeconds: draftTimeout,
            thinkingEffort: draftThinkingEffort
        )
        let key = draftAPIKey
        isFetchingModels = true
        modelFetchHint = nil
        modelFetchFailed = false

        Task {
            do {
                let models = try await state.fetchPhotoAIModels(profile: profile, apiKey: key)
                availableModels = models
                modelFetchFailed = false
                modelFetchHint = usesManualModelTextField
                    ? "已获取 \(models.count) 个可用模型，点击右侧下拉即可切换。"
                    : "已获取 \(models.count) 个可用模型，请在上方下拉框直接选择。"
                let trimmed = draftModel.trimmingCharacters(in: .whitespacesAndNewlines)
                if (trimmed.isEmpty || trimmed == "vision-model"), let first = models.first {
                    draftModel = first
                }
            } catch {
                modelFetchFailed = true
                modelFetchHint = error.localizedDescription
            }
            isFetchingModels = false
        }
    }
}
