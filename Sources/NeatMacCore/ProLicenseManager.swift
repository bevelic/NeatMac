import CryptoKit
import Foundation

public enum ProLicensePlan: String, Codable, Equatable, Sendable {
    case lifetime
    case year
    case month
    case week

    public var codePrefix: String {
        switch self {
        case .lifetime: return "LIFE"
        case .year: return "YEAR"
        case .month: return "MON"
        case .week: return "WEEK"
        }
    }

    public var durationDays: Int? {
        switch self {
        case .lifetime: return nil
        case .year: return 365
        case .month: return 30
        case .week: return 7
        }
    }

    public var displayTitle: String {
        switch self {
        case .lifetime: return L10n.t("永久买断版", "Lifetime")
        case .year: return L10n.t("年付版", "Annual")
        case .month: return L10n.t("月付版", "Monthly")
        case .week: return L10n.t("周付版", "Weekly")
        }
    }

    public static func from(codePrefix: String) -> ProLicensePlan? {
        switch codePrefix.uppercased() {
        case "LIFE": return .lifetime
        case "YEAR": return .year
        case "MON": return .month
        case "WEEK": return .week
        default: return nil
        }
    }
}

public struct ProLicenseState: Codable, Equatable, Sendable {
    public let isActivated: Bool
    public let maskedKey: String?
    public let plan: ProLicensePlan?
    public let activatedAt: Date?
    public let expiresAt: Date?
    public let isTrialPreviewPhase: Bool

    public init(
        isActivated: Bool = false,
        maskedKey: String? = nil,
        plan: ProLicensePlan? = nil,
        activatedAt: Date? = nil,
        expiresAt: Date? = nil,
        isTrialPreviewPhase: Bool = false
    ) {
        self.isActivated = isActivated
        self.maskedKey = maskedKey
        self.plan = plan
        self.activatedAt = activatedAt
        self.expiresAt = expiresAt
        self.isTrialPreviewPhase = isTrialPreviewPhase
    }
}

/// Manages NeatMac Pro license keys with HMAC-SHA256 cryptographic signature validation
/// (`NM-LIFE-XXXX-XXXX-XXXX`, `NM-YEAR-...`, `NM-MON-...`, `NM-WEEK-...`) and plan expiry tracking.
public final class ProLicenseManager: @unchecked Sendable {
    private static let signingSalt = "NeatMac:ProLicense:HMAC:v1:bevelic-2026"
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    private static let keyStorageKey = "NeatMac.proLicense.key"
    private static let planStorageKey = "NeatMac.proLicense.plan"
    private static let dateStorageKey = "NeatMac.proLicense.activatedAt"
    private static let expiryStorageKey = "NeatMac.proLicense.expiresAt"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public static func computeSignature(planCode: String, bodyPart: String) -> String {
        let key = SymmetricKey(data: Data(signingSalt.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data("\(planCode)-\(bodyPart)".utf8), using: key)
        let bytes = Array(mac)
        var out = ""
        for i in 0..<4 {
            out.append(alphabet[Int(bytes[i]) % alphabet.count])
        }
        return out
    }

    public static func generateKey(plan: ProLicensePlan) -> String {
        func randomSegment(_ count: Int) -> String {
            String((0..<count).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
        }
        let p1 = randomSegment(4)
        let p2 = randomSegment(4)
        let sig = computeSignature(planCode: plan.codePrefix, bodyPart: "\(p1)-\(p2)")
        return "NM-\(plan.codePrefix)-\(p1)-\(p2)-\(sig)"
    }

    public static func validateSignedKey(_ rawKey: String) -> (valid: Bool, normalizedKey: String, plan: ProLicensePlan?) {
        let clean = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let parts = clean.split(separator: "-").map(String.init)
        guard parts.count == 5, parts[0] == "NM",
              let plan = ProLicensePlan.from(codePrefix: parts[1]),
              parts[2].count == 4, parts[3].count == 4, parts[4].count == 4 else {
            return (false, clean, nil)
        }
        let expected = computeSignature(planCode: plan.codePrefix, bodyPart: "\(parts[2])-\(parts[3])")
        guard parts[4] == expected else {
            return (false, clean, nil)
        }
        return (true, clean, plan)
    }

    public func currentState() -> ProLicenseState {
        guard let savedKey = defaults.string(forKey: Self.keyStorageKey), !savedKey.isEmpty else {
            return ProLicenseState()
        }
        let check = Self.validateSignedKey(savedKey)
        guard check.valid, let plan = check.plan else {
            return ProLicenseState()
        }
        let activatedAt = defaults.object(forKey: Self.dateStorageKey) as? Date
        let expiresAt = defaults.object(forKey: Self.expiryStorageKey) as? Date
        if let expiresAt, expiresAt <= Date() {
            return ProLicenseState(
                isActivated: false,
                maskedKey: Self.mask(key: savedKey),
                plan: plan,
                activatedAt: activatedAt,
                expiresAt: expiresAt,
                isTrialPreviewPhase: false
            )
        }
        return ProLicenseState(
            isActivated: true,
            maskedKey: Self.mask(key: savedKey),
            plan: plan,
            activatedAt: activatedAt,
            expiresAt: expiresAt,
            isTrialPreviewPhase: false
        )
    }

    public func storedRawKey() -> String? {
        defaults.string(forKey: Self.keyStorageKey)
    }

    /// Activates Pro with a cryptographically signed license key (`NM-LIFE/YEAR/MON/WEEK-...`).
    public func activate(
        licenseKey rawKey: String,
        serverActivatedAt: Date? = nil,
        serverExpiresAt: Date? = nil
    ) -> (succeeded: Bool, message: String, state: ProLicenseState) {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (false, L10n.t("请输入授权码", "Please enter a license key"), currentState())
        }

        let check = Self.validateSignedKey(trimmed)
        guard check.valid, let plan = check.plan else {
            return (false, L10n.t("授权码无效，请检查拼写后重试", "Invalid license key; please check and try again"), currentState())
        }

        let now = serverActivatedAt ?? Date()
        let expiry: Date? = serverExpiresAt ?? plan.durationDays.map { Calendar.current.date(byAdding: .day, value: $0, to: now) ?? now.addingTimeInterval(Double($0) * 86400) }

        if let expiry, expiry <= Date() {
            return (false, L10n.t("该授权码已过期", "This license key has expired"), currentState())
        }

        defaults.set(check.normalizedKey, forKey: Self.keyStorageKey)
        defaults.set(plan.rawValue, forKey: Self.planStorageKey)
        defaults.set(now, forKey: Self.dateStorageKey)
        if let expiry {
            defaults.set(expiry, forKey: Self.expiryStorageKey)
        } else {
            defaults.removeObject(forKey: Self.expiryStorageKey)
        }

        let state = currentState()
        return (
            true,
            L10n.t("NeatMac Pro 已激活（\(plan.displayTitle)）", "NeatMac Pro activated (\(plan.displayTitle))"),
            state
        )
    }

    public func deactivate() -> ProLicenseState {
        defaults.removeObject(forKey: Self.keyStorageKey)
        defaults.removeObject(forKey: Self.planStorageKey)
        defaults.removeObject(forKey: Self.dateStorageKey)
        defaults.removeObject(forKey: Self.expiryStorageKey)
        return currentState()
    }

    public static func mask(key: String) -> String {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > 8 else {
            if clean.count <= 4 { return String(repeating: "•", count: clean.count) }
            return "\(clean.prefix(2))••••\(clean.suffix(2))"
        }
        return "\(clean.prefix(7))••••\(clean.suffix(4))"
    }
}
