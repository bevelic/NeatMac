import Foundation
import Security

public enum VisionAPIProtocol: String, CaseIterable, Codable, Identifiable, Sendable {
    case openAICompatible = "openai"
    case anthropic = "anthropic"
    case gemini = "gemini"
    case ollamaNative = "ollama"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .openAICompatible: return "OpenAI 兼容接口（通用）"
        case .anthropic: return "Anthropic 原生接口（Claude）"
        case .gemini: return "Google Gemini 原生接口"
        case .ollamaNative: return "Ollama 原生接口（本地）"
        }
    }

    public var shortTitle: String {
        switch self {
        case .openAICompatible: return "OpenAI 兼容"
        case .anthropic: return "Claude 原生"
        case .gemini: return "Gemini 原生"
        case .ollamaNative: return "Ollama 本地"
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .ollamaNative: return false
        case .openAICompatible, .anthropic, .gemini: return true
        }
    }
}

public enum PhotoAIThinkingEffort: String, CaseIterable, Codable, Identifiable, Sendable {
    case `default` = "default"
    case off = "off"
    case low = "low"
    case medium = "medium"
    case high = "high"
    case xhigh = "xhigh"
    case max = "max"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .default: return "默认（跟随模型）"
        case .off: return "关闭思考（off · 极速）"
        case .low: return "低（low · 较快）"
        case .medium: return "中（medium · 均衡）"
        case .high: return "高（high · 深度）"
        case .xhigh: return "极高（xhigh）"
        case .max: return "最大（max）"
        }
    }

    public var openAIReasoningEffort: String? {
        switch self {
        case .default: return nil
        case .off: return "none"
        case .low: return "low"
        case .medium: return "medium"
        case .high: return "high"
        case .xhigh, .max: return "high"
        }
    }

    public var openRouterEffort: String? {
        switch self {
        case .default: return nil
        case .off: return "none"
        case .low: return "low"
        case .medium: return "medium"
        case .high: return "high"
        case .xhigh: return "xhigh"
        case .max: return "max"
        }
    }

    public var thinkingTokenBudget: Int? {
        switch self {
        case .default: return nil
        case .off: return 0
        case .low: return 512
        case .medium: return 2048
        case .high: return 4096
        case .xhigh: return 8192
        case .max: return 16384
        }
    }
}

public enum VisionProviderPreset: String, CaseIterable, Identifiable, Sendable {
    case openAI = "OpenAI (GPT-4o mini)"
    case geminiNative = "Google Gemini (原生)"
    case anthropicNative = "Anthropic Claude (原生)"
    case qwenVL = "通义千问 Qwen-VL (阿里云)"
    case miniMax = "MiniMax"
    case zhipuGLM = "智谱 GLM-4.5V / GLM-4V"
    case siliconFlow = "硅基流动 SiliconFlow"
    case openRouter = "OpenRouter"
    case ollamaLocal = "Ollama 本地模型（免费离线）"
    case lmStudioLocal = "LM Studio 本地模型（免费离线）"
    case custom = "自定义兼容服务"

    public var id: String { rawValue }

    public func makeProfile() -> PhotoAIProfile {
        switch self {
        case .openAI:
            return PhotoAIProfile(
                name: "OpenAI GPT-4o mini",
                apiProtocol: .openAICompatible,
                baseURL: "https://api.openai.com/v1",
                model: "gpt-4o-mini"
            )
        case .geminiNative:
            return PhotoAIProfile(
                name: "Google Gemini 2.5 Flash",
                apiProtocol: .gemini,
                baseURL: "https://generativelanguage.googleapis.com/v1beta",
                model: "gemini-2.5-flash",
                timeoutSeconds: 90,
                thinkingEffort: .low
            )
        case .anthropicNative:
            return PhotoAIProfile(
                name: "Anthropic Claude Sonnet",
                apiProtocol: .anthropic,
                baseURL: "https://api.anthropic.com/v1",
                model: "claude-sonnet-4-20250514",
                timeoutSeconds: 90,
                thinkingEffort: .default
            )
        case .qwenVL:
            return PhotoAIProfile(
                name: "通义千问 Qwen-VL-Plus",
                apiProtocol: .openAICompatible,
                baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
                model: "qwen-vl-plus",
                timeoutSeconds: 90,
                thinkingEffort: .default
            )
        case .miniMax:
            return PhotoAIProfile(
                name: "MiniMax M4",
                apiProtocol: .anthropic,
                baseURL: "https://api.minimax.cn/anthropic",
                model: "MiniMax-M4",
                maxConcurrency: 2,
                timeoutSeconds: 120,
                thinkingEffort: .low
            )
        case .zhipuGLM:
            return PhotoAIProfile(
                name: "智谱 GLM-4.5V",
                apiProtocol: .openAICompatible,
                baseURL: "https://open.bigmodel.cn/api/paas/v4",
                model: "glm-4.5v",
                timeoutSeconds: 90,
                thinkingEffort: .off
            )
        case .siliconFlow:
            return PhotoAIProfile(
                name: "硅基流动 Qwen2.5-VL",
                apiProtocol: .openAICompatible,
                baseURL: "https://api.siliconflow.cn/v1",
                model: "Qwen/Qwen2.5-VL-72B-Instruct",
                timeoutSeconds: 90,
                thinkingEffort: .default
            )
        case .openRouter:
            return PhotoAIProfile(
                name: "OpenRouter Gemini Flash",
                apiProtocol: .openAICompatible,
                baseURL: "https://openrouter.ai/api/v1",
                model: "google/gemini-2.5-flash",
                timeoutSeconds: 90,
                thinkingEffort: .low
            )
        case .ollamaLocal:
            return PhotoAIProfile(
                name: "Ollama 本地 (Qwen2.5-VL)",
                apiProtocol: .ollamaNative,
                baseURL: "http://127.0.0.1:11434",
                model: "qwen2.5vl:7b",
                maxConcurrency: 1,
                timeoutSeconds: 120
            )
        case .lmStudioLocal:
            return PhotoAIProfile(
                name: "LM Studio 本地模型",
                apiProtocol: .openAICompatible,
                baseURL: "http://127.0.0.1:1234/v1",
                model: "local-model",
                maxConcurrency: 1,
                timeoutSeconds: 120
            )
        case .custom:
            return PhotoAIProfile(
                name: "自定义视觉大模型",
                apiProtocol: .openAICompatible,
                baseURL: "https://api.example.com/v1",
                model: "vision-model"
            )
        }
    }

    /// Detects which built-in provider a Base URL / protocol corresponds to.
    public static func detect(baseURL: String, apiProtocol: VisionAPIProtocol) -> VisionProviderPreset {
        let lower = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("minimax.cn") || lower.contains("minimax.io") || lower.contains("minimaxi.com") {
            return .miniMax
        }
        if lower.contains("api.openai.com") {
            return .openAI
        }
        if lower.contains("generativelanguage.googleapis.com") || apiProtocol == .gemini {
            return .geminiNative
        }
        if lower.contains("api.anthropic.com") {
            return .anthropicNative
        }
        if lower.contains("dashscope") {
            return .qwenVL
        }
        if lower.contains("bigmodel.cn") || lower.contains("api.z.ai") {
            return .zhipuGLM
        }
        if lower.contains("siliconflow") {
            return .siliconFlow
        }
        if lower.contains("openrouter.ai") {
            return .openRouter
        }
        if lower.contains(":11434") || apiProtocol == .ollamaNative {
            return .ollamaLocal
        }
        if lower.contains(":1234") {
            return .lmStudioLocal
        }
        return .custom
    }

    /// Protocols officially supported by this provider (hides unsupported protocols in UI).
    public var supportedProtocols: [VisionAPIProtocol] {
        switch self {
        case .openAI, .lmStudioLocal:
            return [.openAICompatible]
        case .anthropicNative:
            return [.anthropic]
        case .geminiNative:
            return [.gemini, .openAICompatible]
        case .ollamaLocal:
            return [.ollamaNative, .openAICompatible]
        case .miniMax, .qwenVL, .zhipuGLM, .siliconFlow, .openRouter:
            return [.anthropic, .openAICompatible]
        case .custom:
            return VisionAPIProtocol.allCases
        }
    }

    /// Official Base URL for the selected protocol when switching protocols in settings.
    public func baseURL(for apiProtocol: VisionAPIProtocol, currentURL: String = "") -> String? {
        let lower = currentURL.lowercased()
        switch self {
        case .miniMax:
            let host = lower.contains("minimax.io") ? "https://api.minimax.io" : "https://api.minimax.cn"
            switch apiProtocol {
            case .anthropic: return "\(host)/anthropic"
            case .openAICompatible: return "\(host)/v1"
            default: return nil
            }
        case .openAI:
            return apiProtocol == .openAICompatible ? "https://api.openai.com/v1" : nil
        case .geminiNative:
            switch apiProtocol {
            case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
            case .openAICompatible: return "https://generativelanguage.googleapis.com/v1beta/openai"
            default: return nil
            }
        case .anthropicNative:
            return apiProtocol == .anthropic ? "https://api.anthropic.com/v1" : nil
        case .qwenVL:
            let host = lower.contains("dashscope-intl")
                ? "https://dashscope-intl.aliyuncs.com"
                : "https://dashscope.aliyuncs.com"
            switch apiProtocol {
            case .openAICompatible: return "\(host)/compatible-mode/v1"
            case .anthropic: return "\(host)/apps/anthropic"
            default: return nil
            }
        case .zhipuGLM:
            let isGlobal = lower.contains("api.z.ai")
            switch apiProtocol {
            case .openAICompatible:
                return isGlobal ? "https://api.z.ai/api/paas/v4" : "https://open.bigmodel.cn/api/paas/v4"
            case .anthropic:
                return isGlobal ? "https://api.z.ai/api/anthropic" : "https://open.bigmodel.cn/api/anthropic"
            default: return nil
            }
        case .siliconFlow:
            switch apiProtocol {
            case .openAICompatible: return "https://api.siliconflow.cn/v1"
            case .anthropic: return "https://api.siliconflow.cn"
            default: return nil
            }
        case .openRouter:
            switch apiProtocol {
            case .openAICompatible: return "https://openrouter.ai/api/v1"
            case .anthropic: return "https://openrouter.ai/api"
            default: return nil
            }
        case .ollamaLocal:
            switch apiProtocol {
            case .ollamaNative: return "http://127.0.0.1:11434"
            case .openAICompatible: return "http://127.0.0.1:11434/v1"
            default: return nil
            }
        case .lmStudioLocal:
            return apiProtocol == .openAICompatible ? "http://127.0.0.1:1234/v1" : nil
        case .custom:
            return nil
        }
    }

    /// Suggested models shown in the Picker before fetching live models from the provider.
    public var defaultModels: [String] {
        switch self {
        case .openAI:
            return ["gpt-4o-mini", "gpt-4o", "gpt-4.1-mini", "gpt-4.1", "o4-mini"]
        case .geminiNative:
            return ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"]
        case .anthropicNative:
            return ["claude-sonnet-4-20250514", "claude-opus-4-20250514", "claude-3-7-sonnet-20250219"]
        case .miniMax:
            return ["MiniMax-M4", "MiniMax-M4-Highspeed", "MiniMax-M3.1-Flash", "MiniMax-M3"]
        case .qwenVL:
            return ["qwen-vl-plus", "qwen-vl-max", "qwen2.5-vl-72b-instruct"]
        case .zhipuGLM:
            return ["glm-4.5v", "glm-4v-plus", "glm-4v-flash"]
        case .siliconFlow:
            return ["Qwen/Qwen2.5-VL-72B-Instruct", "Qwen/Qwen2.5-VL-7B-Instruct"]
        case .openRouter:
            return ["google/gemini-2.5-flash", "openai/gpt-4o-mini", "anthropic/claude-sonnet-4"]
        case .ollamaLocal:
            return ["qwen2.5vl:7b", "llava:13b"]
        case .lmStudioLocal:
            return ["local-model"]
        case .custom:
            return ["vision-model"]
        }
    }
}

public struct PhotoAIProfile: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var apiProtocol: VisionAPIProtocol
    public var baseURL: String
    public var model: String
    public var customPrompt: String
    public var maxConcurrency: Int
    public var timeoutSeconds: TimeInterval
    public var thinkingEffort: PhotoAIThinkingEffort

    public static let defaultCustomPrompt = """
你是一位资深视觉编辑与人像摄影选片师。请模拟专业人眼的真实审美，对这组同场景照片进行横向对比，果断选出**唯一最佳的 1 张**。

### 评估优先级（不要只看清晰度）
1. **有人物时（权重从高到低）**：
   - **表情与眼神（核心）**：优先选择表情最自然松弛、有感染力、双眼完全睁开且眼神有光/方向自然的瞬间；直接淘汰闭眼、半睁眼、眼神飘忽呆滞、说话张嘴或笑得僵硬的照片。
   - **动作与细节**：优先选择体态舒展、动作定格流畅、无乱发遮眼/遮脸的照片；多人合影优先选择**全员均无明显表情失误**的一张（避免一人好看、另一人闭眼或扭头）。
   - **构图与背景**：主体完整、比例舒适、地平线端正；背景最干净，无路人抢镜或杂物（柱子、树枝等）紧贴/穿过头部。
   - **对焦与光影**：面部与眼部对焦锐利、无运动模糊；曝光自然、肤色通透真实、面部无明显过曝或死黑。
2. **无人物时（风景/静物/建筑等）**：
   - 按 **构图平衡与主体完整 > 光影层次与氛围质感 > 画面干净度（少杂物干扰） > 对焦清晰度与曝光准确度** 综合判断。

### 评分与拉开梯度规则（务必严格遵守）
请先在组内排出真实名次，再按以下档位打分，**切忌把所有照片都挤在 80–90 分之间**：
- **90–96 分（唯一最佳）**：本组综合表现最优的一张。
- **78–84 分（次优 / 有细微差距）**：整体质量不错，但在微表情、眼神、动作或构图上略逊于最佳照片；只要你能看出最佳照片更胜一筹，**必须与最佳照片拉开至少 6–10 分差距**。
- **50–74 分（明显硬伤）**：闭眼/半睁眼、表情僵硬、明显糊片、动作别扭、路人抢镜或构图裁切不佳。
- **例外**：仅当排名前两张在表情、神态、构图与清晰度上几乎完全一致、确实难分高下时，才允许将两张分差控制在 5 分以内。
"""

    public init(
        id: UUID = UUID(),
        name: String,
        apiProtocol: VisionAPIProtocol,
        baseURL: String,
        model: String,
        customPrompt: String = PhotoAIProfile.defaultCustomPrompt,
        maxConcurrency: Int = 3,
        timeoutSeconds: TimeInterval = 60,
        thinkingEffort: PhotoAIThinkingEffort = .default
    ) {
        self.id = id
        self.name = name
        self.apiProtocol = apiProtocol
        self.baseURL = baseURL
        self.model = model
        self.customPrompt = customPrompt
        self.maxConcurrency = max(1, min(6, maxConcurrency))
        self.timeoutSeconds = max(15, min(300, timeoutSeconds))
        self.thinkingEffort = thinkingEffort
    }

    enum CodingKeys: String, CodingKey {
        case id, name, apiProtocol, baseURL, model, customPrompt, maxConcurrency, timeoutSeconds, thinkingEffort
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.apiProtocol = try c.decode(VisionAPIProtocol.self, forKey: .apiProtocol)
        self.baseURL = try c.decode(String.self, forKey: .baseURL)
        self.model = try c.decode(String.self, forKey: .model)
        self.customPrompt = try c.decodeIfPresent(String.self, forKey: .customPrompt) ?? PhotoAIProfile.defaultCustomPrompt
        self.maxConcurrency = try c.decodeIfPresent(Int.self, forKey: .maxConcurrency) ?? 3
        self.timeoutSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .timeoutSeconds) ?? 60
        self.thinkingEffort = try c.decodeIfPresent(PhotoAIThinkingEffort.self, forKey: .thinkingEffort) ?? .default
    }

    public var isLocalEndpoint: Bool {
        let lower = baseURL.lowercased()
        return apiProtocol == .ollamaNative
            || lower.contains("127.0.0.1")
            || lower.contains("localhost")
            || lower.contains("0.0.0.0")
    }
}

/// Securely stores API keys in macOS Keychain keyed by profile UUID.
public final class PhotoAIKeychainStore: @unchecked Sendable {
    private let service: String
    private let lock = NSLock()

    public init(service: String = "com.neatmac.app.photo-ai") {
        self.service = service
    }

    public func loadAPIKey(for profileID: UUID) -> String {
        lock.lock()
        defer { lock.unlock() }

        let account = profileID.uuidString
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else {
            return ""
        }
        return key
    }

    public func saveAPIKey(_ key: String, for profileID: UUID) {
        lock.lock()
        defer { lock.unlock() }

        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = profileID.uuidString
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        if trimmed.isEmpty {
            SecItemDelete(baseQuery as CFDictionary)
            return
        }

        let data = Data(trimmed.utf8)
        let updateAttrs: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(baseQuery as CFDictionary, updateAttrs as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    public func deleteAPIKey(for profileID: UUID) {
        lock.lock()
        defer { lock.unlock() }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileID.uuidString
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Persists configured vision model profiles, API keys, and active profile selection locally.
public final class PhotoAIProfileStore: @unchecked Sendable {
    private struct PersistedState: Codable {
        var profiles: [PhotoAIProfile]
        var activeProfileID: UUID?
        var apiKeys: [String: String]

        enum CodingKeys: String, CodingKey {
            case profiles, activeProfileID, apiKeys
        }

        init(profiles: [PhotoAIProfile], activeProfileID: UUID?, apiKeys: [String: String] = [:]) {
            self.profiles = profiles
            self.activeProfileID = activeProfileID
            self.apiKeys = apiKeys
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.profiles = try c.decode([PhotoAIProfile].self, forKey: .profiles)
            self.activeProfileID = try c.decodeIfPresent(UUID.self, forKey: .activeProfileID)
            self.apiKeys = try c.decodeIfPresent([String: String].self, forKey: .apiKeys) ?? [:]
        }
    }

    private let storageURL: URL
    private let lock = NSLock()
    private var state: PersistedState

    public init(
        storageURL: URL? = nil,
        keychain: PhotoAIKeychainStore = PhotoAIKeychainStore()
    ) {
        _ = keychain
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/NeatMac", isDirectory: true)
            self.storageURL = appSupport.appendingPathComponent("photo-ai-profiles.json", isDirectory: false)
        }
        self.state = Self.load(from: self.storageURL)
    }

    public func allProfiles() -> [PhotoAIProfile] {
        lock.lock()
        defer { lock.unlock() }
        return state.profiles
    }

    public func activeProfile() -> PhotoAIProfile? {
        lock.lock()
        defer { lock.unlock() }
        if let id = state.activeProfileID, let match = state.profiles.first(where: { $0.id == id }) {
            return match
        }
        return state.profiles.first
    }

    public func setActiveProfile(id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard state.profiles.contains(where: { $0.id == id }) else { return }
        state.activeProfileID = id
        persistLocked()
    }

    public func upsert(_ profile: PhotoAIProfile, apiKey: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        if let idx = state.profiles.firstIndex(where: { $0.id == profile.id }) {
            state.profiles[idx] = profile
        } else {
            state.profiles.append(profile)
        }
        if state.activeProfileID == nil {
            state.activeProfileID = profile.id
        }
        if let apiKey {
            let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                state.apiKeys.removeValue(forKey: profile.id.uuidString)
            } else {
                state.apiKeys[profile.id.uuidString] = trimmed
            }
        }
        persistLocked()
    }

    public func remove(id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        state.profiles.removeAll { $0.id == id }
        state.apiKeys.removeValue(forKey: id.uuidString)
        if state.activeProfileID == id {
            state.activeProfileID = state.profiles.first?.id
        }
        persistLocked()
    }

    public func apiKey(for profileID: UUID) -> String {
        lock.lock()
        defer { lock.unlock() }
        return state.apiKeys[profileID.uuidString] ?? ""
    }

    public func setAPIKey(_ key: String, for profileID: UUID) {
        lock.lock()
        defer { lock.unlock() }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            state.apiKeys.removeValue(forKey: profileID.uuidString)
        } else {
            state.apiKeys[profileID.uuidString] = trimmed
        }
        persistLocked()
    }

    private func persistLocked() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(state) {
            try? data.write(to: storageURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
        }
    }

    private static func load(from url: URL) -> PersistedState {
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(PersistedState.self, from: data),
           !decoded.profiles.isEmpty {
            return decoded
        }
        let defaults = [
            VisionProviderPreset.openAI.makeProfile(),
            VisionProviderPreset.geminiNative.makeProfile(),
            VisionProviderPreset.qwenVL.makeProfile(),
            VisionProviderPreset.ollamaLocal.makeProfile()
        ]
        return PersistedState(profiles: defaults, activeProfileID: defaults.first?.id)
    }
}
