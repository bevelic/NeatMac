import Foundation

public enum AppLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case english = "en"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return L10n.t("跟随系统", "Follow System")
        case .zhHans: return "简体中文"
        case .english: return "English"
        }
    }

    public var resolvedIsEnglish: Bool {
        switch self {
        case .zhHans:
            return false
        case .english:
            return true
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh"
            return !preferred.hasPrefix("zh")
        }
    }
}

/// Thread-safe, zero-dependency bilingual helper supporting instant live switching
/// between Simplified Chinese and English across both `swift run` and packaged `.app`.
public enum L10n {
    private static let userDefaultsKey = "NeatMac.appLanguage"
    private static let lock = NSLock()
    private nonisolated(unsafe) static var cachedLanguage: AppLanguage = {
        if let raw = UserDefaults.standard.string(forKey: "NeatMac.appLanguage"),
           let parsed = AppLanguage(rawValue: raw) {
            return parsed
        }
        return .system
    }()

    public static var currentLanguage: AppLanguage {
        get {
            lock.lock()
            defer { lock.unlock() }
            return cachedLanguage
        }
        set {
            lock.lock()
            cachedLanguage = newValue
            lock.unlock()
            UserDefaults.standard.set(newValue.rawValue, forKey: userDefaultsKey)
        }
    }

    public static var isEnglish: Bool {
        currentLanguage.resolvedIsEnglish
    }

    @inline(__always)
    public static func t(_ zh: String, _ en: String) -> String {
        isEnglish ? en : zh
    }
}
