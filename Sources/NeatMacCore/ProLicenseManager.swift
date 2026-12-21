import Foundation

public struct ProLicenseState: Codable, Equatable, Sendable {
    public let isActivated: Bool
    public let maskedKey: String?
    public let activatedAt: Date?
    public let isTrialPreviewPhase: Bool

    public init(
        isActivated: Bool = false,
        maskedKey: String? = nil,
        activatedAt: Date? = nil,
        isTrialPreviewPhase: Bool = true
    ) {
        self.isActivated = isActivated
        self.maskedKey = maskedKey
        self.activatedAt = activatedAt
        self.isTrialPreviewPhase = isTrialPreviewPhase
    }
}

/// Manages NeatMac Pro license activation state.
/// During the current public preview / trial phase, all Pro features remain unlocked
/// and any non-empty activation code is accepted so users can test the activation workflow.
public final class ProLicenseManager: @unchecked Sendable {
    private static let keyStorageKey = "NeatMac.proLicense.key"
    private static let dateStorageKey = "NeatMac.proLicense.activatedAt"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func currentState() -> ProLicenseState {
        guard let savedKey = defaults.string(forKey: Self.keyStorageKey), !savedKey.isEmpty else {
            return ProLicenseState(isActivated: false, maskedKey: nil, activatedAt: nil, isTrialPreviewPhase: true)
        }
        let date = defaults.object(forKey: Self.dateStorageKey) as? Date
        return ProLicenseState(
            isActivated: true,
            maskedKey: Self.mask(key: savedKey),
            activatedAt: date,
            isTrialPreviewPhase: true
        )
    }

    /// Activates Pro with the provided key. In trial preview phase, any non-empty key succeeds.
    public func activate(licenseKey rawKey: String) -> (succeeded: Bool, message: String, state: ProLicenseState) {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (false, L10n.t("请输入激活码", "Please enter an activation code"), currentState())
        }

        let now = Date()
        defaults.set(trimmed, forKey: Self.keyStorageKey)
        defaults.set(now, forKey: Self.dateStorageKey)
        let state = currentState()
        return (
            true,
            L10n.t("NeatMac Pro 已激活（试运行体验阶段）", "NeatMac Pro activated (Trial Preview)"),
            state
        )
    }

    public func deactivate() -> ProLicenseState {
        defaults.removeObject(forKey: Self.keyStorageKey)
        defaults.removeObject(forKey: Self.dateStorageKey)
        return currentState()
    }

    public static func mask(key: String) -> String {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > 8 else {
            if clean.count <= 4 { return String(repeating: "•", count: clean.count) }
            return "\(clean.prefix(2))••••\(clean.suffix(2))"
        }
        return "\(clean.prefix(4))••••\(clean.suffix(4))"
    }
}
