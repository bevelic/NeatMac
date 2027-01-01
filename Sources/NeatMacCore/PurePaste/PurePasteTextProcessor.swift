import AppKit
import Foundation

/// High-performance text, link & URL purification engine with precompiled regex caching,
/// redirect unwrapping, smart code protection, and HTML/RTF dual link extraction.
public final class PurePasteTextProcessor: @unchecked Sendable {
    public static let shared = PurePasteTextProcessor()

    private let cacheLock = NSLock()
    private var regexCache: [String: NSRegularExpression] = [:]

    // Precompiled static regexes for hot paths
    private static let urlRegex: NSRegularExpression = {
        try! NSRegularExpression(
            pattern: #"https?://[^\s<>()\[\]\"'，。！？；：、]+"#,
            options: [.caseInsensitive]
        )
    }()

    private static let htmlAnchorRegex: NSRegularExpression = {
        try! NSRegularExpression(
            pattern: #"<a\b[^>]*?\bhref\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))[^>]*>([\s\S]*?)</a>"#,
            options: [.caseInsensitive]
        )
    }()

    private static let htmlTagRegex: NSRegularExpression = {
        try! NSRegularExpression(pattern: #"<[^>]+>"#, options: [])
    }()

    /// Common Chinese & English website copy-trailer patterns (Zhihu, Juejin, CSDN, Jianshu).
    private static let copyrightTrailerRegexes: [NSRegularExpression] = [
        // Zhihu / Juejin / Jianshu multi-line attribution block at end of copied text
        try! NSRegularExpression(
            pattern: #"(?:\r?\n){1,3}作者：[^\n]+\r?\n链接：https?://[^\n]+\r?\n来源：[^\n]+(?:\r?\n著作权归作者所有[^\n]*)?\s*$"#,
            options: []
        ),
        // CSDN footer attribution
        try! NSRegularExpression(
            pattern: #"(?:\r?\n){1,3}————————————————\s*\r?\n版权声明：本文为CSDN博主[\s\S]{0,400}$"#,
            options: []
        ),
        // Generic "原文链接：https://..." trailer
        try! NSRegularExpression(
            pattern: #"(?:\r?\n){1,2}原文链接：https?://[^\n]+\s*$"#,
            options: []
        )
    ]

    private static let codeSourceBundleIDs: Set<String> = [
        "com.apple.dt.Xcode",
        "com.microsoft.VSCode",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.exafunction.windsurf",
        "dev.zed.Zed",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty",
        "com.sublimetext.4"
    ]

    private static let globalTrackingParams: Set<String> = [
        // Analytics & Ads
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id", "utm_reader",
        "utm_name", "utm_social", "utm_social-type",
        "fbclid", "gclid", "gclsrc", "dclid", "msclkid", "yclid", "ttclid", "twclid", "li_fat_id",
        "mc_cid", "mc_eid", "_hsenc", "_hsmi", "hsctatracking", "igshid", "igsh",
        "ref_src", "ref_url", "mkt_tok", "oly_anon_id", "oly_enc_id", "vero_id",
        "si", "feature", "pp",
        // China platforms tracking params (excluding functional params like xsec_token, p, bvid)
        "spm", "spm_id_from", "from_spmid", "vd_source", "share_source", "share_medium",
        "share_plat", "share_session_id", "share_tag", "share_times", "bbid",
        "xsec_source", "apptime", "share_from", "isappinstalled", "chksm",
        "from_source", "buvid", "plat_id", "unique_k"
    ]

    private static let domainSpecificTrackingParams: [String: Set<String>] = [
        "twitter.com": ["s", "t"],
        "x.com": ["s", "t"],
        "bilibili.com": ["p_from", "seid", "csource", "launch_id", "from_spmid"],
        "amazon.com": ["tag", "ref", "ref_", "pf_rd_r", "pf_rd_p", "pd_rd_r", "pd_rd_w", "pd_rd_wg", "qid", "sr"],
        "amazon.cn": ["tag", "ref", "ref_", "qid", "sr"],
        "taobao.com": ["scm", "pvid", "utparam", "abbucket", "ns"],
        "tmall.com": ["scm", "pvid", "utparam", "abbucket", "ns"],
        "jd.com": ["cu", "utm_user", "ad_od", "jxsid"],
        "zhihu.com": ["utm_oi", "utm_psn", "utm_division"]
    ]

    /// Redirect wrapper hosts -> query parameter holding the real destination URL.
    private static let redirectUnwrapRules: [(hostSuffix: String, pathPrefix: String, paramNames: [String])] = [
        ("link.zhihu.com", "/", ["target"]),
        ("link.csdn.net", "/", ["target"]),
        ("link.juejin.cn", "/", ["target"]),
        ("jianshu.com", "/go-wild", ["url"]),
        ("google.com", "/url", ["q", "url"]),
        ("youtube.com", "/redirect", ["q"]),
        ("c.pc.qq.com", "/", ["pfurl", "url"]),
        ("weixin110.qq.com", "/", ["url"])
    ]

    private static let zeroWidthScalars: Set<Unicode.Scalar> = [
        "\u{200B}", // Zero Width Space
        "\u{200C}", // Zero Width Non-Joiner
        "\u{200D}", // Zero Width Joiner
        "\u{2060}", // Word Joiner
        "\u{FEFF}", // Byte Order Mark / Zero Width No-Break Space
        "\u{00AD}", // Soft Hyphen
        "\u{200E}", // Left-To-Right Mark
        "\u{200F}"  // Right-To-Left Mark
    ]

    public init() {}

    /// Validates whether a custom regex pattern compiles cleanly.
    public static func validateRegex(_ pattern: String) -> String? {
        guard !pattern.isEmpty else { return nil }
        do {
            _ = try NSRegularExpression(pattern: pattern, options: [])
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Transforms plain text (and optional HTML/RTF payloads for link preservation/Markdown conversion).
    public func process(
        plainText: String,
        sourceHTML: String? = nil,
        sourceRTFData: Data? = nil,
        hadRichFormatting: Bool = false,
        sourceBundleID: String? = nil,
        config: PurePasteConfig
    ) -> PurePasteTransformResult {
        let startNs = DispatchTime.now().uptimeNanoseconds
        var text = plainText
        var appliedRules: [String] = []
        var cleanHTML: String? = nil

        let withinHeavyLimit = text.count <= max(1_024, config.maxTransformCharacters)
        let isCodeProtected = config.protectCodeBlocks && isLikelyCode(text: text, sourceBundleID: sourceBundleID)

        // 1. Optional link handling (HTML fast path, RTF fallback for native Apple apps)
        if withinHeavyLimit && config.linkHandling != .stripAll {
            if let html = sourceHTML, !html.isEmpty {
                switch config.linkHandling {
                case .stripAll:
                    break
                case .convertToMarkdown:
                    if let md = convertHTMLWithLinksToMarkdown(
                        html,
                        unwrapRedirects: config.unwrapRedirectLinks,
                        stripTracking: config.stripTrackingParameters,
                        customParams: config.customTrackingParameters
                    ), md != text {
                        text = md
                        appliedRules.append(L10n.t("链接转 Markdown", "Links -> Markdown"))
                    }
                case .preserveCleanLinks:
                    if let cleaned = buildCleanLinkHTML(
                        from: html,
                        unwrapRedirects: config.unwrapRedirectLinks,
                        stripTracking: config.stripTrackingParameters,
                        customParams: config.customTrackingParameters
                    ) {
                        cleanHTML = cleaned
                        appliedRules.append(L10n.t("保留干净超链接", "Clean Links"))
                    }
                }
            } else if let rtfData = sourceRTFData, !rtfData.isEmpty {
                if let extracted = extractLinksFromRTF(
                    rtfData,
                    mode: config.linkHandling,
                    unwrapRedirects: config.unwrapRedirectLinks,
                    stripTracking: config.stripTrackingParameters,
                    customParams: config.customTrackingParameters
                ) {
                    if let md = extracted.markdown, md != text {
                        text = md
                        appliedRules.append(L10n.t("链接转 Markdown", "Links -> Markdown"))
                    } else if let html = extracted.cleanHTML {
                        cleanHTML = html
                        appliedRules.append(L10n.t("保留干净超链接", "Clean Links"))
                    }
                }
            }
        }

        // 2. Zero-width & invisible control characters (fast O(n) scalar pass)
        if config.stripZeroWidthCharacters {
            let stripped = stripZeroWidth(text)
            if stripped != text {
                text = stripped
                appliedRules.append(L10n.t("清除零宽字符", "Strip Zero-Width"))
            }
        }

        // 3. Normalize CRLF/CR to LF (check UTF-8 byte 0x0D because Swift treats "\r\n" as a single grapheme cluster)
        if config.normalizeLineEndingsToLF && text.utf8.contains(0x0D) {
            let normalized = text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            if normalized != text {
                text = normalized
                appliedRules.append(L10n.t("统一换行符", "Normalize LF"))
            }
        }

        // 4. Strip common website copy copyright trailers
        if config.stripCopyrightTrailers && withinHeavyLimit {
            let cleaned = stripCopyrightTrailers(text)
            if cleaned != text {
                text = cleaned
                appliedRules.append(L10n.t("去除版权尾巴", "Strip Copy Trailer"))
            }
        }

        // 5. Trim trailing whitespace per line
        if config.trimTrailingWhitespacePerLine {
            let trimmed = trimTrailingSpacesPerLine(text)
            if trimmed != text {
                text = trimmed
                appliedRules.append(L10n.t("清除行尾空格", "Trim Line Ends"))
            }
        }

        // 6. Collapse consecutive inline spaces (skipped if code protection triggers)
        if config.collapseSpaces && !isCodeProtected {
            let collapsed = collapseConsecutiveSpaces(text)
            if collapsed != text {
                text = collapsed
                appliedRules.append(L10n.t("合并多余空格", "Collapse Spaces"))
            }
        }

        // 7. Unwrap hard line breaks (skipped if code protection triggers)
        if config.unwrapLineBreaks && !isCodeProtected && text.contains("\n") {
            let unwrapped = unwrapHardLineBreaks(text)
            if unwrapped != text {
                text = unwrapped
                appliedRules.append(L10n.t("合并断行", "Unwrap Lines"))
            }
        }

        // 8. Remove blank lines
        if config.removeBlankLines && text.contains("\n") {
            let compact = removeBlankLines(text)
            if compact != text {
                text = compact
                appliedRules.append(L10n.t("去除空行", "Remove Blank Lines"))
            }
        }

        // 9. Trim outer whitespace
        if config.trimOuterWhitespace {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != text {
                text = trimmed
                appliedRules.append(L10n.t("去除首尾空白", "Trim Outer"))
            }
        }

        // 10. Unwrap redirect links & strip URL tracking parameters
        if (config.stripTrackingParameters || config.unwrapRedirectLinks)
            && withinHeavyLimit
            && (text.contains("http://") || text.contains("https://") || text.contains("HTTP://") || text.contains("HTTPS://")) {
            let (cleaned, didUnwrap, didStripParams) = cleanURLsInText(
                text,
                unwrapRedirects: config.unwrapRedirectLinks,
                stripTracking: config.stripTrackingParameters,
                customParams: config.customTrackingParameters
            )
            if cleaned != text {
                text = cleaned
                if didUnwrap {
                    appliedRules.append(L10n.t("还原跳转链接", "Unwrap Redirects"))
                }
                if didStripParams {
                    appliedRules.append(L10n.t("清理追踪参数", "Strip Tracking Params"))
                }
            }
        }

        // 11. Custom find/replace & regex rules
        if withinHeavyLimit && !config.customRules.isEmpty {
            for rule in config.customRules where rule.isEnabled && !rule.pattern.isEmpty {
                let updated = applyCustomRule(rule, to: text)
                if updated != text {
                    text = updated
                    let label = rule.name.isEmpty ? L10n.t("自定义规则", "Custom Rule") : rule.name
                    appliedRules.append(label)
                }
            }
        }

        let didStripFormatting = hadRichFormatting && config.stripRichTextFormatting
        if didStripFormatting && cleanHTML == nil {
            appliedRules.insert(L10n.t("清除富文本格式", "Strip Formatting"), at: 0)
        }

        let elapsedUs = Int((DispatchTime.now().uptimeNanoseconds - startNs) / 1_000)

        return PurePasteTransformResult(
            outputText: text,
            cleanHTML: cleanHTML,
            didModifyText: text != plainText,
            didStripFormatting: didStripFormatting,
            appliedRules: appliedRules,
            durationMicroseconds: max(1, elapsedUs)
        )
    }

    /// Unwraps redirect wrapper URLs (e.g., link.zhihu.com/?target=...) to the real destination.
    public func unwrapRedirectURL(_ rawURL: String) -> String {
        guard let components = URLComponents(string: rawURL),
              let host = components.host?.lowercased(),
              let queryItems = components.queryItems,
              !queryItems.isEmpty else {
            return rawURL
        }

        let path = components.path.lowercased()
        for rule in Self.redirectUnwrapRules {
            let hostMatches = (host == rule.hostSuffix || host.hasSuffix("." + rule.hostSuffix))
            let pathMatches = (rule.pathPrefix == "/" || path.hasPrefix(rule.pathPrefix))
            guard hostMatches && pathMatches else { continue }

            for param in rule.paramNames {
                if let target = queryItems.first(where: { $0.name.lowercased() == param })?.value,
                   !target.isEmpty {
                    let decoded = target.removingPercentEncoding ?? target
                    if decoded.lowercased().hasPrefix("http://") || decoded.lowercased().hasPrefix("https://") {
                        return decoded
                    }
                }
            }
        }
        return rawURL
    }

    /// Cleans tracking parameters from a single URL string.
    public func cleanURLString(_ rawURL: String, unwrapRedirect: Bool = false, customParams: [String] = []) -> String {
        let baseURL = unwrapRedirect ? unwrapRedirectURL(rawURL) : rawURL
        guard var components = URLComponents(string: baseURL),
              let queryItems = components.queryItems,
              !queryItems.isEmpty else {
            return baseURL
        }

        let host = (components.host ?? "").lowercased()
        let customSet = Set(customParams.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })

        var domainSet: Set<String> = []
        for (domain, params) in Self.domainSpecificTrackingParams {
            if host == domain || host.hasSuffix("." + domain) {
                domainSet.formUnion(params)
            }
        }

        let filtered = queryItems.filter { item in
            let key = item.name.lowercased()
            if key.hasPrefix("utm_") { return false }
            if Self.globalTrackingParams.contains(key) { return false }
            if domainSet.contains(key) { return false }
            if customSet.contains(key) { return false }
            return true
        }

        guard filtered.count != queryItems.count else {
            return baseURL
        }

        components.queryItems = filtered.isEmpty ? nil : filtered
        return components.string ?? baseURL
    }

    // MARK: - Private Fast-Path Helpers

    private func isLikelyCode(text: String, sourceBundleID: String?) -> Bool {
        if let bid = sourceBundleID {
            if Self.codeSourceBundleIDs.contains(bid) || bid.hasPrefix("com.jetbrains.") {
                return true
            }
        }
        guard text.contains("\n") else { return false }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        guard lines.count >= 2 else { return false }

        var indentedOrCodeLines = 0
        let sampleCount = min(lines.count, 20)
        for line in lines.prefix(sampleCount) {
            if line.hasPrefix("    ") || line.hasPrefix("\t") || line.hasPrefix("  ") {
                indentedOrCodeLines += 1
            } else if line.contains("{") || line.contains("};") || line.contains("->") || line.contains("func ") || line.contains("import ") || line.contains("const ") {
                indentedOrCodeLines += 1
            }
        }
        return indentedOrCodeLines * 3 >= sampleCount
    }

    private func stripCopyrightTrailers(_ input: String) -> String {
        var result = input
        for regex in Self.copyrightTrailerRegexes {
            let ns = result as NSString
            let range = NSRange(location: 0, length: ns.length)
            if regex.firstMatch(in: result, range: range) != nil {
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
            }
        }
        return result
    }

    private func stripZeroWidth(_ input: String) -> String {
        var found = false
        for scalar in input.unicodeScalars where Self.zeroWidthScalars.contains(scalar) {
            found = true
            break
        }
        guard found else { return input }

        var result = String.UnicodeScalarView()
        result.reserveCapacity(input.unicodeScalars.count)
        for scalar in input.unicodeScalars where !Self.zeroWidthScalars.contains(scalar) {
            result.append(scalar)
        }
        return String(result)
    }

    private func trimTrailingSpacesPerLine(_ input: String) -> String {
        let lines = input.split(separator: "\n", omittingEmptySubsequences: false)
        var changed = false
        var output: [Substring] = []
        output.reserveCapacity(lines.count)

        for line in lines {
            var end = line.endIndex
            while end > line.startIndex {
                let prev = line.index(before: end)
                let ch = line[prev]
                if ch == " " || ch == "\t" {
                    end = prev
                } else {
                    break
                }
            }
            if end != line.endIndex {
                changed = true
            }
            output.append(line[..<end])
        }

        return changed ? output.joined(separator: "\n") : input
    }

    private func collapseConsecutiveSpaces(_ input: String) -> String {
        var result = ""
        result.reserveCapacity(input.count)
        var previousWasSpace = false
        var atLineStart = true
        var changed = false

        for ch in input {
            if ch == "\n" {
                result.append(ch)
                previousWasSpace = false
                atLineStart = true
            } else if ch == " " {
                if atLineStart {
                    result.append(ch)
                } else if !previousWasSpace {
                    result.append(ch)
                    previousWasSpace = true
                } else {
                    changed = true
                }
            } else {
                result.append(ch)
                previousWasSpace = false
                atLineStart = false
            }
        }
        return changed ? result : input
    }

    private func unwrapHardLineBreaks(_ input: String) -> String {
        let paragraphs = input.components(separatedBy: "\n\n")
        var changed = false
        let joinedParagraphs = paragraphs.map { paragraph -> String in
            guard paragraph.contains("\n") else { return paragraph }
            let lines = paragraph.split(separator: "\n", omittingEmptySubsequences: false)
            var buffer = ""
            buffer.reserveCapacity(paragraph.count)
            for (index, rawLine) in lines.enumerated() {
                let line = String(rawLine)
                if index == 0 {
                    buffer.append(line)
                    continue
                }
                let trimmedCurrent = line.trimmingCharacters(in: .whitespaces)
                if trimmedCurrent.hasPrefix("- ") || trimmedCurrent.hasPrefix("* ") || trimmedCurrent.hasPrefix("#") || trimmedCurrent.hasPrefix(">") {
                    buffer.append("\n")
                    buffer.append(line)
                    continue
                }
                changed = true
                if let lastScalar = buffer.unicodeScalars.last,
                   let firstScalar = trimmedCurrent.unicodeScalars.first,
                   isCJK(lastScalar) && isCJK(firstScalar) {
                    buffer.append(trimmedCurrent)
                } else if buffer.hasSuffix("-") && !buffer.hasSuffix(" -") {
                    buffer.removeLast()
                    buffer.append(trimmedCurrent)
                } else {
                    if !buffer.isEmpty && !buffer.hasSuffix(" ") {
                        buffer.append(" ")
                    }
                    buffer.append(trimmedCurrent)
                }
            }
            return buffer
        }
        return changed ? joinedParagraphs.joined(separator: "\n\n") : input
    }

    private func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x3000...0x303F, 0xFF00...0xFFEF:
            return true
        default:
            return false
        }
    }

    private func removeBlankLines(_ input: String) -> String {
        let lines = input.split(separator: "\n", omittingEmptySubsequences: false)
        let nonBlank = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard nonBlank.count != lines.count else { return input }
        return nonBlank.joined(separator: "\n")
    }

    private func cleanURLsInText(
        _ input: String,
        unwrapRedirects: Bool,
        stripTracking: Bool,
        customParams: [String]
    ) -> (text: String, didUnwrap: Bool, didStripParams: Bool) {
        let nsInput = input as NSString
        let matches = Self.urlRegex.matches(in: input, range: NSRange(location: 0, length: nsInput.length))
        guard !matches.isEmpty else { return (input, false, false) }

        var mutable = input
        var didUnwrap = false
        var didStripParams = false

        for match in matches.reversed() {
            guard let swiftRange = Range(match.range, in: mutable) else { continue }
            var rawURL = String(mutable[swiftRange])
            var trailing = ""
            while let last = rawURL.last, ".,;:!?)".contains(last) {
                trailing.insert(last, at: trailing.startIndex)
                rawURL.removeLast()
            }

            var current = rawURL
            if unwrapRedirects {
                let unwrapped = unwrapRedirectURL(current)
                if unwrapped != current {
                    current = unwrapped
                    didUnwrap = true
                }
            }
            if stripTracking {
                let cleaned = cleanURLString(current, unwrapRedirect: false, customParams: customParams)
                if cleaned != current {
                    current = cleaned
                    didStripParams = true
                }
            }

            if current != rawURL {
                mutable.replaceSubrange(swiftRange, with: current + trailing)
            }
        }
        return (mutable, didUnwrap, didStripParams)
    }

    private func applyCustomRule(_ rule: PurePasteCustomRule, to input: String) -> String {
        if !rule.isRegex {
            let options: String.CompareOptions = rule.caseSensitive ? [] : [.caseInsensitive]
            return input.replacingOccurrences(of: rule.pattern, with: rule.replacement, options: options)
        }

        guard let regex = compiledRegex(pattern: rule.pattern, caseSensitive: rule.caseSensitive) else {
            return input
        }
        let nsInput = input as NSString
        let range = NSRange(location: 0, length: nsInput.length)
        return regex.stringByReplacingMatches(in: input, range: range, withTemplate: rule.replacement)
    }

    private func compiledRegex(pattern: String, caseSensitive: Bool) -> NSRegularExpression? {
        let key = "\(caseSensitive ? "1" : "0"):\(pattern)"
        cacheLock.lock()
        if let cached = regexCache[key] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let options: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
        guard let compiled = try? NSRegularExpression(pattern: pattern, options: options) else {
            return nil
        }

        cacheLock.lock()
        if regexCache.count > 128 {
            regexCache.removeAll(keepingCapacity: true)
        }
        regexCache[key] = compiled
        cacheLock.unlock()
        return compiled
    }

    // MARK: - HTML & RTF Link Extraction

    private func convertHTMLWithLinksToMarkdown(
        _ html: String,
        unwrapRedirects: Bool,
        stripTracking: Bool,
        customParams: [String]
    ) -> String? {
        let workingHTML = extractHTMLBody(html)
        let nsWorking = workingHTML as NSString
        let workingMatches = Self.htmlAnchorRegex.matches(in: workingHTML, range: NSRange(location: 0, length: nsWorking.length))
        guard !workingMatches.isEmpty else { return nil }

        var transformed = workingHTML
        for match in workingMatches.reversed() {
            guard let fullRange = Range(match.range, in: transformed) else { continue }
            let href = extractHref(from: match, in: nsWorking)
            let innerHTML = nsWorking.substring(with: match.range(at: 4))
            let label = decodeHTMLEntities(stripHTMLTags(innerHTML)).trimmingCharacters(in: .whitespacesAndNewlines)

            guard let rawHref = href, !rawHref.isEmpty else { continue }
            var finalHref = unwrapRedirects ? unwrapRedirectURL(rawHref) : rawHref
            if stripTracking {
                finalHref = cleanURLString(finalHref, unwrapRedirect: false, customParams: customParams)
            }
            let mdLink = label.isEmpty ? finalHref : "[\(label)](\(finalHref))"
            transformed.replaceSubrange(fullRange, with: mdLink)
        }

        transformed = transformed
            .replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)</(p|div|li|tr|h[1-6])>"#, with: "\n", options: .regularExpression)

        let plain = decodeHTMLEntities(stripHTMLTags(transformed))
            .trimmingCharacters(in: .newlines)
        return plain.isEmpty ? nil : plain
    }

    private func buildCleanLinkHTML(
        from html: String,
        unwrapRedirects: Bool,
        stripTracking: Bool,
        customParams: [String]
    ) -> String? {
        let workingHTML = extractHTMLBody(html)
        let nsWorking = workingHTML as NSString
        let matches = Self.htmlAnchorRegex.matches(in: workingHTML, range: NSRange(location: 0, length: nsWorking.length))
        guard !matches.isEmpty else { return nil }

        var result = ""
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let prefix = nsWorking.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                result.append(escapeHTML(decodeHTMLEntities(stripHTMLTags(prefix))))
            }

            let rawHref = extractHref(from: match, in: nsWorking) ?? ""
            var finalHref = unwrapRedirects ? unwrapRedirectURL(rawHref) : rawHref
            if stripTracking {
                finalHref = cleanURLString(finalHref, unwrapRedirect: false, customParams: customParams)
            }
            let inner = decodeHTMLEntities(stripHTMLTags(nsWorking.substring(with: match.range(at: 4))))
            let safeHref = escapeHTML(finalHref)
            let safeInner = escapeHTML(inner.isEmpty ? finalHref : inner)

            if !safeHref.isEmpty {
                result.append("<a href=\"\(safeHref)\">\(safeInner)</a>")
            } else {
                result.append(safeInner)
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < nsWorking.length {
            let suffix = nsWorking.substring(from: cursor)
            result.append(escapeHTML(decodeHTMLEntities(stripHTMLTags(suffix))))
        }

        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return "<!DOCTYPE html><html><head><meta charset=\"utf-8\"></head><body>\(trimmed)</body></html>"
    }

    private func extractLinksFromRTF(
        _ rtfData: Data,
        mode: PurePasteLinkHandling,
        unwrapRedirects: Bool,
        stripTracking: Bool,
        customParams: [String]
    ) -> (markdown: String?, cleanHTML: String?)? {
        guard let attr = NSAttributedString(rtf: rtfData, documentAttributes: nil),
              attr.length > 0 else {
            return nil
        }

        let fullRange = NSRange(location: 0, length: attr.length)
        var hasAnyLink = false
        attr.enumerateAttribute(.link, in: fullRange, options: []) { value, _, stop in
            if value != nil {
                hasAnyLink = true
                stop.pointee = true
            }
        }
        guard hasAnyLink else { return nil }

        let nsText = attr.string as NSString
        var output = ""

        attr.enumerateAttribute(.link, in: fullRange, options: []) { value, range, _ in
            let chunk = nsText.substring(with: range)
            var urlString: String?
            if let url = value as? URL {
                urlString = url.absoluteString
            } else if let str = value as? String {
                urlString = str
            }

            guard var href = urlString, !href.isEmpty else {
                output.append(mode == .preserveCleanLinks ? escapeHTML(chunk) : chunk)
                return
            }

            if unwrapRedirects {
                href = unwrapRedirectURL(href)
            }
            if stripTracking {
                href = cleanURLString(href, unwrapRedirect: false, customParams: customParams)
            }

            switch mode {
            case .stripAll:
                output.append(chunk)
            case .convertToMarkdown:
                let label = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
                output.append(label.isEmpty ? href : "[\(label)](\(href))")
            case .preserveCleanLinks:
                let safeHref = escapeHTML(href)
                let safeLabel = escapeHTML(chunk.isEmpty ? href : chunk)
                output.append("<a href=\"\(safeHref)\">\(safeLabel)</a>")
            }
        }

        switch mode {
        case .stripAll:
            return nil
        case .convertToMarkdown:
            return (output, nil)
        case .preserveCleanLinks:
            let html = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"></head><body>\(output)</body></html>"
            return (nil, html)
        }
    }

    private func extractHTMLBody(_ html: String) -> String {
        if let bodyStart = html.range(of: "<body", options: .caseInsensitive),
           let tagEnd = html[bodyStart.upperBound...].firstIndex(of: ">"),
           let bodyEnd = html.range(of: "</body>", options: .caseInsensitive) {
            return String(html[html.index(after: tagEnd)..<bodyEnd.lowerBound])
        }
        return html
    }

    private func extractHref(from match: NSTextCheckingResult, in source: NSString) -> String? {
        for group in 1...3 {
            let r = match.range(at: group)
            if r.location != NSNotFound && r.length > 0 {
                return decodeHTMLEntities(source.substring(with: r))
            }
        }
        return nil
    }

    private func stripHTMLTags(_ input: String) -> String {
        let ns = input as NSString
        return Self.htmlTagRegex.stringByReplacingMatches(
            in: input,
            range: NSRange(location: 0, length: ns.length),
            withTemplate: ""
        )
    }

    private func decodeHTMLEntities(_ input: String) -> String {
        guard input.contains("&") else { return input }
        return input
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private func escapeHTML(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
