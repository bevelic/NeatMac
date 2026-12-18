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

    @State private var isTesting = false
    @State private var testStatusMessage: String?
    @State private var testSucceeded = false

    private let accent = NeatTheme.accent(for: .photoCleaner)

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

                // Right editor form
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
                                        ForEach(VisionAPIProtocol.allCases) { proto in
                                            Text(proto.title).tag(proto)
                                        }
                                    }
                                    .labelsHidden()
                                }

                                fieldRow("Base URL") {
                                    TextField("https://api.openai.com/v1", text: $draftBaseURL)
                                        .textFieldStyle(.roundedBorder)
                                }

                                fieldRow("模型名称") {
                                    TextField("例如：gpt-4o-mini / gemini-2.5-flash / qwen2.5vl:7b", text: $draftModel)
                                        .textFieldStyle(.roundedBorder)
                                }

                                fieldRow("API Key") {
                                    VStack(alignment: .leading, spacing: 4) {
                                        SecureField(
                                            draftProtocol == .ollamaNative ? "本地 Ollama 无需填写" : "sk-...（安全保存在系统钥匙串）",
                                            text: $draftAPIKey
                                        )
                                        .textFieldStyle(.roundedBorder)
                                        Text(draftProtocol == .ollamaNative
                                             ? "本地推理完全免费且照片不出本机，请先确保 Ollama 已拉取视觉模型（如 ollama pull qwen2.5vl:7b）。"
                                             : (state.photoScanOptions.analysisResolutionPreset == .original
                                                ? "API Key 仅保存在本机 macOS 钥匙串（Keychain），当前将按原图分辨率发送给大模型。"
                                                : "API Key 仅保存在本机 macOS 钥匙串（Keychain），分析时仅发送压缩后的 \(state.photoScanOptions.analysisMaxPixelDimension)px 预览图。"))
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

                                HStack(spacing: 16) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("并发分组数：\(draftConcurrency)")
                                            .font(.caption.weight(.medium))
                                        Stepper("", value: $draftConcurrency, in: 1...6)
                                            .labelsHidden()
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("单组超时：\(Int(draftTimeout)) 秒")
                                            .font(.caption.weight(.medium))
                                        Stepper("", value: $draftTimeout, in: 20...240, step: 10)
                                            .labelsHidden()
                                    }
                                    Spacer()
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

                            if let status = testStatusMessage {
                                HStack(spacing: 8) {
                                    Image(systemName: testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .foregroundStyle(testSucceeded ? NeatTheme.brandEmerald : NeatTheme.brandCoral)
                                    Text(status)
                                        .font(.caption)
                                        .textSelection(.enabled)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    (testSucceeded ? NeatTheme.brandEmerald : NeatTheme.brandCoral).opacity(0.10),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                            }
                        }
                        .padding(20)
                    } else {
                        Text("请在左侧选择或新增一个视觉大模型配置")
                            .foregroundStyle(.secondary)
                            .padding(40)
                    }
                }
            }
        }
        .frame(width: 780, height: 615)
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
            if let newID {
                loadDraft(for: newID)
            }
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
        draftName = profile.name
        draftProtocol = profile.apiProtocol
        draftBaseURL = profile.baseURL
        draftModel = profile.model
        draftPrompt = profile.customPrompt
        draftConcurrency = profile.maxConcurrency
        draftTimeout = profile.timeoutSeconds
        draftAPIKey = state.photoAIAPIKey(for: id)
    }

    private func saveCurrentDraft() {
        guard let id = selectedProfileID else { return }
        saveDraft(for: id)
    }

    private func saveDraft(for id: UUID) {
        guard state.photoAIProfiles.contains(where: { $0.id == id }) else { return }
        let updated = PhotoAIProfile(
            id: id,
            name: draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名模型" : draftName.trimmingCharacters(in: .whitespacesAndNewlines),
            apiProtocol: draftProtocol,
            baseURL: draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            model: draftModel.trimmingCharacters(in: .whitespacesAndNewlines),
            customPrompt: draftPrompt,
            maxConcurrency: draftConcurrency,
            timeoutSeconds: draftTimeout
        )
        state.savePhotoAIProfile(updated, apiKey: draftAPIKey)
    }

    private func addPreset(_ preset: VisionProviderPreset) {
        saveCurrentDraft()
        let newProfile = preset.makeProfile()
        state.savePhotoAIProfile(newProfile, apiKey: "")
        state.setActivePhotoAIProfile(newProfile.id)
        selectedProfileID = newProfile.id
        loadDraft(for: newProfile.id)
    }

    private func deleteProfile(_ id: UUID) {
        state.deletePhotoAIProfile(id: id)
        selectedProfileID = state.photoAIProfiles.first?.id
        if let next = selectedProfileID {
            loadDraft(for: next)
        }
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
            timeoutSeconds: draftTimeout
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
}
