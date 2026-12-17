import Foundation

/// Shared rules for vendor-nested directories (e.g. `~/Library/Caches/JetBrains/IntelliJIdea2026.1`),
/// versioned folder names, and vendor-specific preference prefixes (e.g. `jetbrains.iu.csat.plist`).
enum VendorProductRules {
    /// Multi-product vendor directories that hold per-app subdirectories inside
    /// `Application Support`, `Caches`, and `Logs`.
    static let knownVendorFolderNames: Set<String> = [
        "jetbrains",
        "adobe",
        "google",
        "microsoft",
        "autodesk",
        "mozilla",
        "atlassian",
        "blizzard",
        "epic",
        "epic games",
        "valve",
        "wondershare",
        "parallels",
        "vmware",
        "oracle"
    ]

    struct JetBrainsProduct: Sendable {
        let canonicalID: String
        let bundleIDPrefixes: [String]
        let folderBases: [String]       // lowercased alphanumeric bases (version stripped)
        let prefCodes: [String]         // e.g. "iu", "idea" for jetbrains.<code/name>.*.plist
    }

    static let jetBrainsProducts: [JetBrainsProduct] = [
        JetBrainsProduct(
            canonicalID: "com.jetbrains.intellij",
            bundleIDPrefixes: ["com.jetbrains.intellij"],
            folderBases: ["intellijidea", "idea"],
            prefCodes: ["iu", "idea", "intellij", "intellijidea"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.intellij.ce",
            bundleIDPrefixes: ["com.jetbrains.intellij.ce"],
            folderBases: ["ideac", "intellijideace"],
            prefCodes: ["ic", "ideac", "intellijce"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.pycharm",
            bundleIDPrefixes: ["com.jetbrains.pycharm"],
            folderBases: ["pycharm", "pycharmce"],
            prefCodes: ["py", "pc", "pycharm"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.webstorm",
            bundleIDPrefixes: ["com.jetbrains.webstorm"],
            folderBases: ["webstorm"],
            prefCodes: ["ws", "webstorm"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.goland",
            bundleIDPrefixes: ["com.jetbrains.goland"],
            folderBases: ["goland"],
            prefCodes: ["go", "goland"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.clion",
            bundleIDPrefixes: ["com.jetbrains.clion"],
            folderBases: ["clion"],
            prefCodes: ["cl", "clion"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.rider",
            bundleIDPrefixes: ["com.jetbrains.rider"],
            folderBases: ["rider"],
            prefCodes: ["rd", "rider"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.phpstorm",
            bundleIDPrefixes: ["com.jetbrains.phpstorm"],
            folderBases: ["phpstorm"],
            prefCodes: ["ps", "phpstorm"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.rubymine",
            bundleIDPrefixes: ["com.jetbrains.rubymine"],
            folderBases: ["rubymine"],
            prefCodes: ["rm", "rubymine"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.datagrip",
            bundleIDPrefixes: ["com.jetbrains.datagrip"],
            folderBases: ["datagrip"],
            prefCodes: ["dg", "datagrip"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.dataspell",
            bundleIDPrefixes: ["com.jetbrains.dataspell"],
            folderBases: ["dataspell"],
            prefCodes: ["ds", "dataspell"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.rustrover",
            bundleIDPrefixes: ["com.jetbrains.rustrover"],
            folderBases: ["rustrover"],
            prefCodes: ["rr", "rustrover"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.appcode",
            bundleIDPrefixes: ["com.jetbrains.appcode"],
            folderBases: ["appcode"],
            prefCodes: ["oc", "appcode"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.fleet",
            bundleIDPrefixes: ["com.jetbrains.fleet", "fleet.app"],
            folderBases: ["fleet"],
            prefCodes: ["fl", "fleet"]
        ),
        JetBrainsProduct(
            canonicalID: "com.jetbrains.toolbox",
            bundleIDPrefixes: ["com.jetbrains.toolbox"],
            folderBases: ["toolbox"],
            prefCodes: ["toolbox"]
        )
    ]

    /// Strips trailing version suffixes (e.g. "IntelliJIdea2026.1" -> "intellijidea", "Photoshop 2026" -> "photoshop")
    /// and collapses whitespace/hyphens/underscores.
    static func normalizedBaseName(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Strip common trailing version patterns: e.g. "2026.1", "2026.1.2", "-2026.1", " 2026", " v3.2", " 2"
        let pattern = #"[\s._-]*(?:v)?\d+(?:\.\d+)*(?:[\s._-]*(?:eap|beta|rc\d*|preview))?$"#
        if let range = s.range(of: pattern, options: .regularExpression) {
            s.removeSubrange(range)
        }
        return s.filter { $0.isLetter || $0.isNumber }
    }

    /// Returns the vendor token from a reverse-DNS bundle ID (e.g., `com.jetbrains.intellij` -> `jetbrains`).
    static func vendorToken(from bundleID: String) -> String? {
        let parts = bundleID.lowercased().split(separator: ".")
        guard parts.count >= 3 else { return nil }
        let vendor = String(parts[1])
        return vendor.count >= 3 ? vendor : nil
    }

    /// Returns matching JetBrains product metadata for a given bundle ID, if any.
    static func jetBrainsProduct(forBundleID bundleID: String) -> JetBrainsProduct? {
        let lower = bundleID.lowercased()
        guard lower.contains("jetbrains") || lower.hasPrefix("fleet.") else { return nil }
        // Check more specific CE prefix before base intellij
        if lower == "com.jetbrains.intellij.ce" || lower.hasPrefix("com.jetbrains.intellij.ce.") {
            return jetBrainsProducts.first { $0.canonicalID == "com.jetbrains.intellij.ce" }
        }
        return jetBrainsProducts.first { product in
            product.bundleIDPrefixes.contains { prefix in
                lower == prefix || lower.hasPrefix(prefix + ".")
            }
        }
    }

    /// Maps a JetBrains folder name (e.g. `IntelliJIdea2026.1`) to a canonical Bundle ID (e.g. `com.jetbrains.intellij`).
    static func jetBrainsCanonicalID(forFolderName folderName: String) -> String? {
        let base = normalizedBaseName(folderName)
        guard !base.isEmpty else { return nil }
        for product in jetBrainsProducts {
            if product.folderBases.contains(base) {
                return product.canonicalID
            }
        }
        return nil
    }

    /// Maps a JetBrains preference file name (e.g. `jetbrains.iu.csat.plist`) to a canonical Bundle ID.
    static func jetBrainsCanonicalID(forPreferenceFile fileName: String) -> String? {
        var lower = fileName.lowercased()
        if lower.hasSuffix(".plist") {
            lower = String(lower.dropLast(".plist".count))
        }
        guard lower.hasPrefix("jetbrains.") else { return nil }
        let parts = lower.split(separator: ".").map(String.init)
        guard parts.count >= 2 else { return nil }
        let code = parts[1]
        for product in jetBrainsProducts {
            if product.prefCodes.contains(code) {
                return product.canonicalID
            }
        }
        return nil
    }
}
