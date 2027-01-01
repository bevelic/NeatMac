import Foundation

public enum PurePasteLinkHandling: String, Codable, CaseIterable, Identifiable, Sendable {
    case stripAll
    case preserveCleanLinks
    case convertToMarkdown

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .stripAll:
            return L10n.t("纯文本（清除全部格式与链接）", "Plain Text (Strip All)")
        case .preserveCleanLinks:
            return L10n.t("保留干净超链接（清除字体与样式）", "Keep Clean Links")
        case .convertToMarkdown:
            return L10n.t("将超链接转为 Markdown 格式", "Convert Links to Markdown")
        }
    }

    public var shortTitle: String {
        switch self {
        case .stripAll:
            return L10n.t("纯文本", "Plain Text")
        case .preserveCleanLinks:
            return L10n.t("保留链接", "Keep Links")
        case .convertToMarkdown:
            return L10n.t("Markdown 链接", "Markdown")
        }
    }
}

public enum PurePasteAppFilterMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case excludeListed
    case includeOnlyListed

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .excludeListed:
            return L10n.t("排除列表（忽略以下应用）", "Exclude Listed Apps")
        case .includeOnlyListed:
            return L10n.t("白名单（仅对以下应用生效）", "Only Listed Apps")
        }
    }
}

public struct PurePasteCustomRule: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var pattern: String
    public var replacement: String
    public var isRegex: Bool
    public var caseSensitive: Bool
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        pattern: String,
        replacement: String = "",
        isRegex: Bool = false,
        caseSensitive: Bool = false,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.pattern = pattern
        self.replacement = replacement
        self.isRegex = isRegex
        self.caseSensitive = caseSensitive
        self.isEnabled = isEnabled
    }
}

public struct PurePasteAppRule: Identifiable, Codable, Equatable, Sendable {
    public var id: String { bundleIdentifier }
    public var bundleIdentifier: String
    public var displayName: String

    public init(bundleIdentifier: String, displayName: String) {
        self.bundleIdentifier = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        self.displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct PurePasteConfig: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var stripRichTextFormatting: Bool
    public var linkHandling: PurePasteLinkHandling

    // Precise text control
    public var trimOuterWhitespace: Bool
    public var trimTrailingWhitespacePerLine: Bool
    public var removeBlankLines: Bool
    public var collapseSpaces: Bool
    public var unwrapLineBreaks: Bool
    public var normalizeLineEndingsToLF: Bool
    public var stripZeroWidthCharacters: Bool
    public var stripCopyrightTrailers: Bool
    public var protectCodeBlocks: Bool

    // URL purification
    public var stripTrackingParameters: Bool
    public var unwrapRedirectLinks: Bool
    public var customTrackingParameters: [String]

    // Custom rules
    public var customRules: [PurePasteCustomRule]

    // Smart exceptions
    public var ignorePasswordManagers: Bool
    public var ignoreNonTextContent: Bool
    public var ignoreCompositeObjects: Bool
    public var appFilterMode: PurePasteAppFilterMode
    public var appRules: [PurePasteAppRule]

    // Performance guardrail (skip heavy regex/URL passes above this character count)
    public var maxTransformCharacters: Int

    public init(
        isEnabled: Bool = false,
        stripRichTextFormatting: Bool = true,
        linkHandling: PurePasteLinkHandling = .stripAll,
        trimOuterWhitespace: Bool = false,
        trimTrailingWhitespacePerLine: Bool = true,
        removeBlankLines: Bool = false,
        collapseSpaces: Bool = false,
        unwrapLineBreaks: Bool = false,
        normalizeLineEndingsToLF: Bool = true,
        stripZeroWidthCharacters: Bool = true,
        stripCopyrightTrailers: Bool = false,
        protectCodeBlocks: Bool = true,
        stripTrackingParameters: Bool = true,
        unwrapRedirectLinks: Bool = true,
        customTrackingParameters: [String] = [],
        customRules: [PurePasteCustomRule] = [],
        ignorePasswordManagers: Bool = true,
        ignoreNonTextContent: Bool = true,
        ignoreCompositeObjects: Bool = true,
        appFilterMode: PurePasteAppFilterMode = .excludeListed,
        appRules: [PurePasteAppRule] = PurePasteConfig.defaultExcludedApps,
        maxTransformCharacters: Int = 512_000
    ) {
        self.isEnabled = isEnabled
        self.stripRichTextFormatting = stripRichTextFormatting
        self.linkHandling = linkHandling
        self.trimOuterWhitespace = trimOuterWhitespace
        self.trimTrailingWhitespacePerLine = trimTrailingWhitespacePerLine
        self.removeBlankLines = removeBlankLines
        self.collapseSpaces = collapseSpaces
        self.unwrapLineBreaks = unwrapLineBreaks
        self.normalizeLineEndingsToLF = normalizeLineEndingsToLF
        self.stripZeroWidthCharacters = stripZeroWidthCharacters
        self.stripCopyrightTrailers = stripCopyrightTrailers
        self.protectCodeBlocks = protectCodeBlocks
        self.stripTrackingParameters = stripTrackingParameters
        self.unwrapRedirectLinks = unwrapRedirectLinks
        self.customTrackingParameters = customTrackingParameters
        self.customRules = customRules
        self.ignorePasswordManagers = ignorePasswordManagers
        self.ignoreNonTextContent = ignoreNonTextContent
        self.ignoreCompositeObjects = ignoreCompositeObjects
        self.appFilterMode = appFilterMode
        self.appRules = appRules
        self.maxTransformCharacters = maxTransformCharacters
    }

    public static let defaultExcludedApps: [PurePasteAppRule] = [
        PurePasteAppRule(bundleIdentifier: "com.apple.iWork.Keynote", displayName: "Keynote"),
        PurePasteAppRule(bundleIdentifier: "com.apple.iWork.Numbers", displayName: "Numbers"),
        PurePasteAppRule(bundleIdentifier: "com.apple.iWork.Pages", displayName: "Pages"),
        PurePasteAppRule(bundleIdentifier: "com.figma.Desktop", displayName: "Figma"),
        PurePasteAppRule(bundleIdentifier: "com.microsoft.Excel", displayName: "Microsoft Excel"),
        PurePasteAppRule(bundleIdentifier: "com.microsoft.Powerpoint", displayName: "Microsoft PowerPoint"),
    ]

    /// True if any text-level mutation rule is enabled (used for zero-copy fast path).
    public var hasTextTransformationsEnabled: Bool {
        trimOuterWhitespace
            || trimTrailingWhitespacePerLine
            || removeBlankLines
            || collapseSpaces
            || unwrapLineBreaks
            || normalizeLineEndingsToLF
            || stripZeroWidthCharacters
            || stripCopyrightTrailers
            || stripTrackingParameters
            || unwrapRedirectLinks
            || customRules.contains(where: { $0.isEnabled && !$0.pattern.isEmpty })
    }
}

public struct PurePasteTransformResult: Equatable, Sendable {
    public let outputText: String
    public let cleanHTML: String?
    public let didModifyText: Bool
    public let didStripFormatting: Bool
    public let appliedRules: [String]
    public let durationMicroseconds: Int

    public init(
        outputText: String,
        cleanHTML: String? = nil,
        didModifyText: Bool,
        didStripFormatting: Bool,
        appliedRules: [String],
        durationMicroseconds: Int
    ) {
        self.outputText = outputText
        self.cleanHTML = cleanHTML
        self.didModifyText = didModifyText
        self.didStripFormatting = didStripFormatting
        self.appliedRules = appliedRules
        self.durationMicroseconds = durationMicroseconds
    }

    public var didChangeAnything: Bool {
        didModifyText || didStripFormatting || cleanHTML != nil
    }
}

public struct PurePasteEventSummary: Equatable, Sendable {
    public let timestamp: Date
    public let sourceAppName: String?
    public let appliedRules: [String]
    public let originalCharCount: Int
    public let resultCharCount: Int
    public let durationMicroseconds: Int
    public let previewText: String

    public init(
        timestamp: Date = Date(),
        sourceAppName: String?,
        appliedRules: [String],
        originalCharCount: Int,
        resultCharCount: Int,
        durationMicroseconds: Int,
        previewText: String
    ) {
        self.timestamp = timestamp
        self.sourceAppName = sourceAppName
        self.appliedRules = appliedRules
        self.originalCharCount = originalCharCount
        self.resultCharCount = resultCharCount
        self.durationMicroseconds = durationMicroseconds
        self.previewText = previewText
    }
}

public final class PurePasteConfigStore: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()
    private var cachedConfig: PurePasteConfig

    public init(fileURL: URL? = nil) {
        let resolvedURL = fileURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NeatMac", isDirectory: true)
            .appendingPathComponent("pure_paste_config.json", isDirectory: false)
        self.fileURL = resolvedURL
        self.cachedConfig = Self.loadFromDisk(url: resolvedURL)
    }

    public func load() -> PurePasteConfig {
        lock.lock()
        defer { lock.unlock() }
        return cachedConfig
    }

    public func save(_ config: PurePasteConfig) {
        lock.lock()
        cachedConfig = config
        let url = fileURL
        lock.unlock()

        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: url, options: .atomic)
        } catch {
            // Keep in-memory state intact if disk write fails.
        }
    }

    private static func loadFromDisk(url: URL) -> PurePasteConfig {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(PurePasteConfig.self, from: data) else {
            return PurePasteConfig()
        }
        return decoded
    }
}
