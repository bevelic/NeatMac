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

public enum VisionProviderPreset: String, CaseIterable, Identifiable, Sendable {
    case openAI = "OpenAI (GPT-4o mini)"
    case geminiNative = "Google Gemini (原生)"
    case anthropicNative = "Anthropic Claude (原生)"
    case qwenVL = "通义千问 Qwen-VL (阿里云)"
    case zhipuGLM = "智谱 GLM-4V"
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
                model: "gemini-2.5-flash"
            )
        case .anthropicNative:
            return PhotoAIProfile(
                name: "Anthropic Claude Sonnet",
                apiProtocol: .anthropic,
                baseURL: "https://api.anthropic.com/v1",
                model: "claude-sonnet-4-20250514"
            )
        case .qwenVL:
            return PhotoAIProfile(
                name: "通义千问 Qwen-VL-Plus",
                apiProtocol: .openAICompatible,
                baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
                model: "qwen-vl-plus"
            )
        case .zhipuGLM:
            return PhotoAIProfile(
                name: "智谱 GLM-4V-Flash",
                apiProtocol: .openAICompatible,
                baseURL: "https://open.bigmodel.cn/api/paas/v4",
                model: "glm-4v-flash"
            )
        case .siliconFlow:
            return PhotoAIProfile(
                name: "硅基流动 Qwen2.5-VL",
                apiProtocol: .openAICompatible,
                baseURL: "https://api.siliconflow.cn/v1",
                model: "Qwen/Qwen2.5-VL-72B-Instruct"
            )
        case .openRouter:
            return PhotoAIProfile(
                name: "OpenRouter Gemini Flash",
                apiProtocol: .openAICompatible,
                baseURL: "https://openrouter.ai/api/v1",
                model: "google/gemini-2.5-flash"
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

    public static let defaultCustomPrompt = """
优先选择人物表情最自然、双眼睁开（不闭眼/半睁眼）、眼神看镜头、面部与主体对焦最清晰、构图更完整、曝光自然的照片。若无人物，则优先选择画面最清晰、构图平衡、光线质感最好的一张。
"""

    public init(
        id: UUID = UUID(),
        name: String,
        apiProtocol: VisionAPIProtocol,
        baseURL: String,
        model: String,
        customPrompt: String = PhotoAIProfile.defaultCustomPrompt,
        maxConcurrency: Int = 3,
        timeoutSeconds: TimeInterval = 60
    ) {
        self.id = id
        self.name = name
        self.apiProtocol = apiProtocol
        self.baseURL = baseURL
        self.model = model
        self.customPrompt = customPrompt
        self.maxConcurrency = max(1, min(6, maxConcurrency))
        self.timeoutSeconds = max(15, min(300, timeoutSeconds))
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

/// Persists configured vision model profiles and active profile selection.
public final class PhotoAIProfileStore: @unchecked Sendable {
    private struct PersistedState: Codable {
        var profiles: [PhotoAIProfile]
        var activeProfileID: UUID?
    }

    private let storageURL: URL
    private let keychain: PhotoAIKeychainStore
    private let lock = NSLock()
    private var state: PersistedState

    public init(
        storageURL: URL? = nil,
        keychain: PhotoAIKeychainStore = PhotoAIKeychainStore()
    ) {
        self.keychain = keychain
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
        if let idx = state.profiles.firstIndex(where: { $0.id == profile.id }) {
            state.profiles[idx] = profile
        } else {
            state.profiles.append(profile)
        }
        if state.activeProfileID == nil {
            state.activeProfileID = profile.id
        }
        persistLocked()
        lock.unlock()

        if let apiKey {
            keychain.saveAPIKey(apiKey, for: profile.id)
        }
    }

    public func remove(id: UUID) {
        lock.lock()
        state.profiles.removeAll { $0.id == id }
        if state.activeProfileID == id {
            state.activeProfileID = state.profiles.first?.id
        }
        persistLocked()
        lock.unlock()

        keychain.deleteAPIKey(for: id)
    }

    public func apiKey(for profileID: UUID) -> String {
        keychain.loadAPIKey(for: profileID)
    }

    public func setAPIKey(_ key: String, for profileID: UUID) {
        keychain.saveAPIKey(key, for: profileID)
    }

    private func persistLocked() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(state) {
            try? data.write(to: storageURL, options: .atomic)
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
