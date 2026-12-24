import CryptoKit
import Foundation
import IOKit

// MARK: - Product IDs

/// Official Alipay Vibe Pay (NowPay Direct) product IDs (`out_product_id`).
public enum AlipayNowPayProductIDs {
    /// 永久买断模式 (ONE_TIME)
    public static let lifetime = "DIRECT_f539e176c3c939e7bf89a8d592f52e78"
    /// 固定周期时长包模式 (ONE_TIME_DURATION)
    public static let duration = "DIRECT_0daad976734d3920845577adfcbf7276"
}

// MARK: - Device Identity (external_buyer_id)

/// Provides a stable, privacy-preserving `external_buyer_id` bound to the current Mac hardware UUID.
/// No account registration or login is required; the same ID is sent across purchase, consult, and quota APIs.
public enum DeviceIdentityProvider {
    private static let fallbackKey = "NeatMac.nowPay.fallbackBuyerId"

    public static func stableBuyerID(defaults: UserDefaults = .standard) -> String {
        if let hardwareUUID = readHardwareUUID(), !hardwareUUID.isEmpty {
            return hashBuyerID(raw: hardwareUUID)
        }
        if let cached = defaults.string(forKey: fallbackKey), !cached.isEmpty {
            return cached
        }
        let generated = hashBuyerID(raw: UUID().uuidString)
        defaults.set(generated, forKey: fallbackKey)
        return generated
    }

    public static func hashBuyerID(raw: String) -> String {
        let digest = SHA256.hash(data: Data("NeatMac:NowPay:v1:\(raw)".utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "nm_mac_\(hex.prefix(24))"
    }

    /// Generates a deterministic `external_buyer_id` from a user-entered email/phone/account
    /// so one Pro purchase can be shared across up to 3 Macs.
    public static func accountBuyerID(from rawAccount: String) -> String {
        let normalized = rawAccount.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digest = SHA256.hash(data: Data("NeatMac:NowPay:Account:v1:\(normalized)".utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "nm_usr_\(hex.prefix(24))"
    }

    public static func currentDeviceName() -> String {
        Host.current().localizedName ?? "Mac"
    }

    private static func readHardwareUUID() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let cfValue = IORegistryEntryCreateCFProperty(
            service,
            kIOPlatformUUIDKey as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return nil
        }
        return cfValue as? String
    }
}

// MARK: - Models

public enum NowPayDecision: String, Codable, Equatable, Sendable {
    case allow = "ALLOW"
    case purchaseRequired = "PURCHASE_REQUIRED"
    case deny = "DENY"
}

public struct NowPaySkuInfo: Codable, Equatable, Identifiable, Sendable {
    public var id: String { skuId }
    public let skuId: String
    public let title: String
    public let priceYuan: String
    public let durationDays: Int?
    public let durationLabel: String?
    public let quotaQuantity: Int?
    public let quotaUnit: String?

    public init(
        skuId: String,
        title: String,
        priceYuan: String,
        durationDays: Int? = nil,
        durationLabel: String? = nil,
        quotaQuantity: Int? = nil,
        quotaUnit: String? = nil
    ) {
        self.skuId = skuId
        self.title = title
        self.priceYuan = priceYuan
        self.durationDays = durationDays
        self.durationLabel = durationLabel
        self.quotaQuantity = quotaQuantity
        self.quotaUnit = quotaUnit
    }
}

public struct NowPayProductInfo: Codable, Equatable, Identifiable, Sendable {
    public var id: String { outProductId }
    public let outProductId: String
    public let plan: String // "lifetime" | "duration" | "quota"
    public let chargeType: String // "ONE_TIME" | "ONE_TIME_DURATION" | "QUANTITY"
    public let title: String
    public let subtitle: String?
    public let capabilityStatus: String
    public let isEnabled: Bool
    public let skus: [NowPaySkuInfo]

    public init(
        outProductId: String,
        plan: String,
        chargeType: String,
        title: String,
        subtitle: String? = nil,
        capabilityStatus: String = "ENABLED",
        isEnabled: Bool = true,
        skus: [NowPaySkuInfo] = []
    ) {
        self.outProductId = outProductId
        self.plan = plan
        self.chargeType = chargeType
        self.title = title
        self.subtitle = subtitle
        self.capabilityStatus = capabilityStatus
        self.isEnabled = isEnabled
        self.skus = skus
    }
}

public struct NowPayProductsResponse: Codable, Equatable, Sendable {
    public let mode: String
    public let products: [NowPayProductInfo]
}

public struct NowPayPurchaseOrder: Codable, Equatable, Sendable {
    public let outRequestNo: String
    public let outProductId: String
    public let purchaseUrl: String
    public let purchaseQrCode: String?
    public let expireTime: String?
    public let mode: String

    /// Returns the direct Alipay app scheme URL (`alipays://...`) for native QR rendering so Alipay's
    /// scanner jumps straight to the payment confirmation sheet instead of an intermediate web QR page.
    /// Falls back to `purchaseQrCode` if `purchaseUrl` is empty.
    public var scannableURL: String {
        if !purchaseUrl.isEmpty {
            return purchaseUrl
        }
        return purchaseQrCode ?? ""
    }

    public var webBrowserURL: URL? {
        if let qr = purchaseQrCode, qr.hasPrefix("http://") || qr.hasPrefix("https://"), let url = URL(string: qr) {
            return url
        }
        if purchaseUrl.hasPrefix("http://") || purchaseUrl.hasPrefix("https://"), let url = URL(string: purchaseUrl) {
            return url
        }
        return nil
    }

    public init(
        outRequestNo: String,
        outProductId: String,
        purchaseUrl: String,
        purchaseQrCode: String? = nil,
        expireTime: String? = nil,
        mode: String = "live"
    ) {
        self.outRequestNo = outRequestNo
        self.outProductId = outProductId
        self.purchaseUrl = purchaseUrl
        self.purchaseQrCode = purchaseQrCode
        self.expireTime = expireTime
        self.mode = mode
    }

    private struct RawPayload: Codable {
        let purchaseQrCode: String?
        let expireTime: String?

        enum CodingKeys: String, CodingKey {
            case purchaseQrCode = "purchase_qr_code"
            case expireTime = "expire_time"
        }
    }

    enum CodingKeys: String, CodingKey {
        case outRequestNo = "out_request_no"
        case outProductId = "out_product_id"
        case purchaseUrl = "purchase_url"
        case purchaseQrCode = "purchase_qr_code"
        case expireTime = "expire_time"
        case raw
        case mode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.outRequestNo = try c.decode(String.self, forKey: .outRequestNo)
        self.outProductId = try c.decode(String.self, forKey: .outProductId)
        self.purchaseUrl = try c.decodeIfPresent(String.self, forKey: .purchaseUrl) ?? ""
        self.mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "live"
        let rawObj = try c.decodeIfPresent(RawPayload.self, forKey: .raw)
        self.purchaseQrCode = try c.decodeIfPresent(String.self, forKey: .purchaseQrCode) ?? rawObj?.purchaseQrCode
        self.expireTime = try c.decodeIfPresent(String.self, forKey: .expireTime) ?? rawObj?.expireTime
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(outRequestNo, forKey: .outRequestNo)
        try c.encode(outProductId, forKey: .outProductId)
        try c.encode(purchaseUrl, forKey: .purchaseUrl)
        try c.encodeIfPresent(purchaseQrCode, forKey: .purchaseQrCode)
        try c.encodeIfPresent(expireTime, forKey: .expireTime)
        try c.encode(mode, forKey: .mode)
    }
}

public struct NowPayBoundDevice: Codable, Equatable, Identifiable, Sendable {
    public var id: String { deviceId }
    public let deviceId: String
    public let deviceName: String
    public let boundAt: String?
    public let lastSeenAt: String?

    public init(deviceId: String, deviceName: String, boundAt: String? = nil, lastSeenAt: String? = nil) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.boundAt = boundAt
        self.lastSeenAt = lastSeenAt
    }
}

public struct NowPayUnbindResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let maxDevices: Int
    public let boundDevices: [NowPayBoundDevice]
}

public struct NowPayEntitlementState: Codable, Equatable, Sendable {
    public let decision: NowPayDecision
    public let hasActivePro: Bool
    public let activePlan: String?
    public let activeProductId: String?
    public let validFrom: String?
    public let validUntil: String?
    public let purchaseUrl: String?
    public let maxDevices: Int?
    public let boundDevices: [NowPayBoundDevice]?
    public let deviceLimitExceeded: Bool?
    public let error: String?
    public let mode: String
    public let checkedAt: String?

    public init(
        decision: NowPayDecision = .purchaseRequired,
        hasActivePro: Bool = false,
        activePlan: String? = nil,
        activeProductId: String? = nil,
        validFrom: String? = nil,
        validUntil: String? = nil,
        purchaseUrl: String? = nil,
        maxDevices: Int? = 3,
        boundDevices: [NowPayBoundDevice]? = nil,
        deviceLimitExceeded: Bool? = false,
        error: String? = nil,
        mode: String = "live",
        checkedAt: String? = nil
    ) {
        self.decision = decision
        self.hasActivePro = hasActivePro
        self.activePlan = activePlan
        self.activeProductId = activeProductId
        self.validFrom = validFrom
        self.validUntil = validUntil
        self.purchaseUrl = purchaseUrl
        self.maxDevices = maxDevices
        self.boundDevices = boundDevices
        self.deviceLimitExceeded = deviceLimitExceeded
        self.error = error
        self.mode = mode
        self.checkedAt = checkedAt
    }

    public static let inactive = NowPayEntitlementState()

    /// Checks whether a cached entitlement is still valid locally (respects `validUntil` & 3-device seat limit).
    public var isCurrentlyValid: Bool {
        guard hasActivePro, decision == .allow, deviceLimitExceeded != true else { return false }
        guard let validUntil, !validUntil.isEmpty else { return true }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let expiry = formatter.date(from: validUntil) ?? ISO8601DateFormatter().date(from: validUntil) {
            return expiry > Date()
        }
        return true
    }

    public var formattedValidUntil: String? {
        guard let validUntil, !validUntil.isEmpty else { return nil }
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = isoFrac.date(from: validUntil) ?? ISO8601DateFormatter().date(from: validUntil) else {
            return validUntil
        }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    public var planSummaryTitle: String {
        if activePlan == "lifetime" {
            return L10n.t("NeatMac Pro 终身版", "NeatMac Pro Lifetime")
        }
        if let until = formattedValidUntil {
            return L10n.t("NeatMac Pro 订阅版（有效期至 \(until)）", "NeatMac Pro Subscription (valid until \(until))")
        }
        return L10n.t("NeatMac Pro 订阅版", "NeatMac Pro Subscription")
    }
}

public struct NowPayQuotaBalance: Codable, Equatable, Sendable {
    public let outProductId: String
    public let quotaUnit: String
    public let total: Int
    public let used: Int
    public let remaining: Int
    public let mode: String

    enum CodingKeys: String, CodingKey {
        case outProductId = "out_product_id"
        case quotaUnit = "quota_unit"
        case total
        case used
        case remaining
        case mode
    }
}

public struct NowPayQuotaVerifyResult: Codable, Equatable, Sendable {
    public let outRequestNo: String
    public let status: String // "SUCCESS" | "PENDING" | "FAILED" | "NOT_FOUND"
    public let consumedQuantity: Int?
    public let remaining: Int?
    public let error: String?
    public let mode: String?

    enum CodingKeys: String, CodingKey {
        case outRequestNo = "out_request_no"
        case status
        case consumedQuantity = "consumed_quantity"
        case remaining
        case error
        case mode
    }
}

public enum AlipayNowPayError: LocalizedError, Sendable {
    case invalidEndpoint(String)
    case serverError(Int, String)
    case missingPurchaseURL

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint(let raw):
            return L10n.t("服务地址无效：\(raw)", "Invalid service URL: \(raw)")
        case .serverError(let status, let msg):
            return L10n.t("请求失败 (\(status))：\(msg)", "Request failed (\(status)): \(msg)")
        case .missingPurchaseURL:
            return L10n.t("获取支付二维码失败，请稍后重试", "Could not load payment QR code; please try again")
        }
    }
}

// MARK: - Client

/// Client for NeatMac's Alipay NowPay Direct backend relay.
/// Keeps RSA2 signing strictly on the server while managing purchase creation,
/// authoritative entitlement consultation, and idempotent quota verification.
public final class AlipayNowPayClient: @unchecked Sendable {
    public static let defaultBaseURL = "https://pay.bevelic.com"
    /// Background entitlement re-verification interval (7 days).
    public static let backgroundRefreshInterval: TimeInterval = 7 * 24 * 3600
    /// Offline grace period before prompting the user to reconnect and re-verify (14 days).
    public static let offlineGracePeriod: TimeInterval = 14 * 24 * 3600

    private static let baseURLStorageKey = "NeatMac.nowPay.serverBaseURL"
    private static let cachedEntitlementKey = "NeatMac.nowPay.cachedEntitlement"
    private static let lastVerifiedAtKey = "NeatMac.nowPay.lastVerifiedAt"

    private let session: URLSession
    private let defaults: UserDefaults

    public init(session: URLSession = .shared, defaults: UserDefaults = .standard) {
        self.session = session
        self.defaults = defaults
    }

    public var serverBaseURL: String {
        get {
            let saved = defaults.string(forKey: Self.baseURLStorageKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let saved, !saved.isEmpty else { return Self.defaultBaseURL }
            // Auto-migrate legacy local dev URL to production endpoint
            if saved == "http://127.0.0.1:8787" || saved == "http://localhost:8787" {
                defaults.removeObject(forKey: Self.baseURLStorageKey)
                return Self.defaultBaseURL
            }
            return saved
        }
        set {
            let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty || clean == Self.defaultBaseURL {
                defaults.removeObject(forKey: Self.baseURLStorageKey)
            } else {
                defaults.set(clean.hasSuffix("/") ? String(clean.dropLast()) : clean, forKey: Self.baseURLStorageKey)
            }
        }
    }

    public func loadCachedEntitlement() -> NowPayEntitlementState {
        guard let data = defaults.data(forKey: Self.cachedEntitlementKey),
              let decoded = try? JSONDecoder().decode(NowPayEntitlementState.self, from: data) else {
            return .inactive
        }
        // Ignore stale local mock entitlements in production
        if decoded.mode == "mock" && serverBaseURL == Self.defaultBaseURL {
            return .inactive
        }
        return decoded
    }

    public func loadLastVerifiedAt() -> Date? {
        if defaults.object(forKey: Self.lastVerifiedAtKey) != nil {
            let ts = defaults.double(forKey: Self.lastVerifiedAtKey)
            if ts > 0 { return Date(timeIntervalSince1970: ts) }
        }
        // Fallback to cached state's `checkedAt` for users upgrading from older versions
        let cached = loadCachedEntitlement()
        if let raw = cached.checkedAt, !raw.isEmpty {
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let parsed = isoFrac.date(from: raw) ?? ISO8601DateFormatter().date(from: raw) {
                return parsed
            }
        }
        return nil
    }

    public func saveLastVerifiedAt(_ date: Date) {
        defaults.set(date.timeIntervalSince1970, forKey: Self.lastVerifiedAtKey)
    }

    public func daysSinceLastVerification(now: Date = Date()) -> Int? {
        guard let last = loadLastVerifiedAt() else { return nil }
        return max(0, Int(floor(now.timeIntervalSince(last) / 86_400 + 1e-6)))
    }

    /// Returns true if a cached active Pro entitlement is due for its 7-day background check.
    public func needsBackgroundRefresh(now: Date = Date()) -> Bool {
        let cached = loadCachedEntitlement()
        guard cached.isCurrentlyValid else { return false }
        guard let last = loadLastVerifiedAt() else { return true }
        return now.timeIntervalSince(last) >= Self.backgroundRefreshInterval
    }

    /// Returns true if a cached active Pro entitlement has been offline without a successful
    /// verification for more than 14 days and requires the user to reconnect.
    public func isOfflineGraceExpired(now: Date = Date()) -> Bool {
        let cached = loadCachedEntitlement()
        guard cached.isCurrentlyValid else { return false }
        guard let last = loadLastVerifiedAt() else { return false }
        return now.timeIntervalSince(last) > Self.offlineGracePeriod
    }

    public func saveCachedEntitlement(_ state: NowPayEntitlementState, verifiedAt: Date = Date()) {
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Self.cachedEntitlementKey)
        }
        saveLastVerifiedAt(verifiedAt)
    }

    public func clearCachedEntitlement() {
        defaults.removeObject(forKey: Self.cachedEntitlementKey)
        defaults.removeObject(forKey: Self.lastVerifiedAtKey)
    }

    public static func makeIdempotentRequestNo(prefix: String = "nm") -> String {
        let ts = Int(Date().timeIntervalSince1970)
        let rand = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10).lowercased()
        return "\(prefix)_\(ts)_\(rand)"
    }

    // 1. Query sellable products & pricing (charge.query)
    public func fetchProducts() async throws -> NowPayProductsResponse {
        try await get(path: "/api/nowpay/products")
    }

    // 2. Create purchase link (purchase.create)
    public func createPurchase(
        outProductId: String,
        skuId: String? = nil,
        externalBuyerId: String,
        outRequestNo: String = AlipayNowPayClient.makeIdempotentRequestNo(prefix: "buy")
    ) async throws -> NowPayPurchaseOrder {
        var payload: [String: String] = [
            "outRequestNo": outRequestNo,
            "outProductId": outProductId,
            "externalBuyerId": externalBuyerId
        ]
        if let skuId, !skuId.isEmpty {
            payload["skuId"] = skuId
        }
        let order: NowPayPurchaseOrder = try await post(path: "/api/nowpay/purchase", body: payload)
        guard !order.scannableURL.isEmpty else {
            throw AlipayNowPayError.missingPurchaseURL
        }
        return order
    }

    // 3. Authoritative entitlement consult (purchase.consult) with 3-device seat check
    public func consultEntitlement(
        externalBuyerId: String,
        deviceId: String? = nil,
        deviceName: String? = nil,
        outProductId: String? = nil
    ) async throws -> NowPayEntitlementState {
        var payload: [String: String] = ["externalBuyerId": externalBuyerId]
        if let deviceId, !deviceId.isEmpty {
            payload["deviceId"] = deviceId
        }
        if let deviceName, !deviceName.isEmpty {
            payload["deviceName"] = deviceName
        }
        if let outProductId, !outProductId.isEmpty {
            payload["outProductId"] = outProductId
        }
        let state: NowPayEntitlementState = try await post(path: "/api/nowpay/consult", body: payload)
        saveCachedEntitlement(state)
        return state
    }

    /// Retries entitlement consult after payment returns in case Alipay settlement takes 1–3 seconds.
    public func consultEntitlementWithRetry(
        externalBuyerId: String,
        deviceId: String? = nil,
        deviceName: String? = nil,
        maxAttempts: Int = 3,
        delayNanoseconds: UInt64 = 1_500_000_000
    ) async throws -> NowPayEntitlementState {
        var latest: NowPayEntitlementState = .inactive
        for attempt in 0..<max(1, maxAttempts) {
            latest = try await consultEntitlement(
                externalBuyerId: externalBuyerId,
                deviceId: deviceId,
                deviceName: deviceName
            )
            if latest.isCurrentlyValid || latest.deviceLimitExceeded == true {
                return latest
            }
            if attempt + 1 < maxAttempts {
                try await Task.sleep(nanoseconds: delayNanoseconds)
            }
        }
        return latest
    }

    /// Unbinds a previously bound Mac seat (max 3 devices per buyer).
    public func unbindDevice(externalBuyerId: String, deviceId: String) async throws -> NowPayUnbindResponse {
        try await post(
            path: "/api/nowpay/devices/unbind",
            body: [
                "externalBuyerId": externalBuyerId,
                "deviceId": deviceId
            ]
        )
    }

    public struct OnlineLicenseResponse: Codable, Equatable, Sendable {
        public let ok: Bool
        public let code: String?
        public let plan: String?
        public let activatedAt: String?
        public let expiresAt: String?
        public let maxDevices: Int?
        public let boundDevices: [NowPayBoundDevice]?
        public let deviceLimitExceeded: Bool?
        public let error: String?
    }

    /// Redeems or verifies a signed license key against the cloud KV store (enforces revocation & 3-Mac seats).
    public func activateLicenseOnline(code: String, deviceId: String, deviceName: String) async throws -> OnlineLicenseResponse {
        try await post(
            path: "/api/nowpay/license/activate",
            body: [
                "code": code,
                "deviceId": deviceId,
                "deviceName": deviceName
            ]
        )
    }

    // 4. Quota balance query (quota.query)
    public func queryQuota(outProductId: String, externalBuyerId: String) async throws -> NowPayQuotaBalance {
        try await post(
            path: "/api/nowpay/quota/query",
            body: [
                "outProductId": outProductId,
                "externalBuyerId": externalBuyerId
            ]
        )
    }

    // 5. Idempotent quota verification / deduction (quota.verify)
    public func verifyQuota(
        outRequestNo: String = AlipayNowPayClient.makeIdempotentRequestNo(prefix: "use"),
        outProductId: String,
        externalBuyerId: String,
        quantity: Int = 1,
        scene: String = "default"
    ) async throws -> NowPayQuotaVerifyResult {
        struct VerifyPayload: Encodable {
            let outRequestNo: String
            let outProductId: String
            let externalBuyerId: String
            let quantity: Int
            let scene: String
        }
        return try await post(
            path: "/api/nowpay/quota/verify",
            body: VerifyPayload(
                outRequestNo: outRequestNo,
                outProductId: outProductId,
                externalBuyerId: externalBuyerId,
                quantity: quantity,
                scene: scene
            )
        )
    }

    // 6. Quota verification recovery without double-deduction (quota.refresh)
    public func refreshQuota(
        outRequestNo: String,
        outProductId: String,
        externalBuyerId: String
    ) async throws -> NowPayQuotaVerifyResult {
        try await post(
            path: "/api/nowpay/quota/refresh",
            body: [
                "outRequestNo": outRequestNo,
                "outProductId": outProductId,
                "externalBuyerId": externalBuyerId
            ]
        )
    }

    // MARK: - HTTP Helpers

    private func makeURL(path: String) throws -> URL {
        let raw = serverBaseURL + path
        guard let url = URL(string: raw) else {
            throw AlipayNowPayError.invalidEndpoint(raw)
        }
        return url
    }

    private func get<T: Decodable>(path: String) async throws -> T {
        var req = URLRequest(url: try makeURL(path: path))
        req.httpMethod = "GET"
        req.timeoutInterval = 12
        return try await perform(req)
    }

    private func post<Body: Encodable, T: Decodable>(path: String, body: Body) async throws -> T {
        var req = URLRequest(url: try makeURL(path: path))
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        return try await perform(req)
    }

    private func perform<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AlipayNowPayError.serverError(0, "Invalid HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            if let errDict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errMsg = errDict["error"] as? String {
                throw AlipayNowPayError.serverError(http.statusCode, errMsg)
            }
            throw AlipayNowPayError.serverError(http.statusCode, bodyText)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
