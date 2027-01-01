import AppKit
import Foundation
import Testing
@testable import NeatMacCore

@Suite("PurePaste Tests")
struct PurePasteTests {
    @Test("URL cleaner unwraps redirects and strips tracking parameters while keeping functional params")
    func urlCleaningAndRedirectUnwrap() {
        let processor = PurePasteTextProcessor()
        var config = PurePasteConfig()
        config.unwrapRedirectLinks = true
        config.stripTrackingParameters = true
        config.customTrackingParameters = ["my_ref"]

        // Zhihu redirect wrapping a tracked URL
        let zhihuInput = "阅读：https://link.zhihu.com/?target=https%3A%2F%2Fexample.com%2Fpost%3Fid%3D99%26utm_source%3Dzhihu%26fbclid%3Dabc%26my_ref%3D1"
        let res1 = processor.process(plainText: zhihuInput, config: config)
        #expect(res1.outputText == "阅读：https://example.com/post?id=99")
        #expect(res1.didModifyText)

        // Bilibili URL: keep p=2 (functional), remove spm_id_from & vd_source
        let biliInput = "https://www.bilibili.com/video/BV1xx411c7mD/?p=2&spm_id_from=333.1007&vd_source=deadbeef"
        let res2 = processor.process(plainText: biliInput, config: config)
        #expect(res2.outputText == "https://www.bilibili.com/video/BV1xx411c7mD/?p=2")

        // X/Twitter: strip domain-specific s & t
        let xInput = "https://x.com/user/status/123456?s=20&t=abcdef"
        let res3 = processor.process(plainText: xInput, config: config)
        #expect(res3.outputText == "https://x.com/user/status/123456")
    }

    @Test("Text normalization handles zero-width chars, line endings, spaces, line unwrap, and copyright trailers")
    func textNormalizationRules() {
        let processor = PurePasteTextProcessor()
        var config = PurePasteConfig()
        config.stripZeroWidthCharacters = true
        config.normalizeLineEndingsToLF = true
        config.trimTrailingWhitespacePerLine = true
        config.collapseSpaces = true
        config.unwrapLineBreaks = true
        config.stripCopyrightTrailers = true
        config.trimOuterWhitespace = true
        config.protectCodeBlocks = false

        let input = "  你好\u{200B}世界   \r\n继续  同一段\r\n\r\n第二段\n- 列表项\n作者：张三\n链接：https://zhihu.com/question/1\n来源：知乎\n著作权归作者所有。  "
        let res = processor.process(plainText: input, config: config)
        #expect(res.outputText == "你好世界继续 同一段\n\n第二段\n- 列表项")
    }

    @Test("Smart code protection preserves indentation and line breaks for IDE sources")
    func smartCodeProtection() {
        let processor = PurePasteTextProcessor()
        var config = PurePasteConfig()
        config.collapseSpaces = true
        config.unwrapLineBreaks = true
        config.protectCodeBlocks = true

        let code = "func greet() {\n    let x  =  1\n    print(x)\n}"
        let res = processor.process(
            plainText: code,
            sourceBundleID: "com.apple.dt.Xcode",
            config: config
        )
        #expect(res.outputText == code)
        #expect(!res.didModifyText)
    }

    @Test("HTML and RTF link handling converts to Markdown or preserves clean HTML links")
    func htmlAndRtfLinkHandling() {
        let processor = PurePasteTextProcessor()
        let html = #"<html><body><p style="font-size:24px;color:red">Visit <a href="https://example.com/?utm_source=web&id=7" style="color:blue">Example</a> now.</p></body></html>"#

        var mdConfig = PurePasteConfig()
        mdConfig.linkHandling = .convertToMarkdown
        mdConfig.stripTrackingParameters = true
        let mdRes = processor.process(plainText: "Visit Example now.", sourceHTML: html, hadRichFormatting: true, config: mdConfig)
        #expect(mdRes.outputText == "Visit [Example](https://example.com/?id=7) now.")

        var cleanLinkConfig = PurePasteConfig()
        cleanLinkConfig.linkHandling = .preserveCleanLinks
        cleanLinkConfig.stripTrackingParameters = true
        let cleanRes = processor.process(plainText: "Visit Example now.", sourceHTML: html, hadRichFormatting: true, config: cleanLinkConfig)
        #expect(cleanRes.cleanHTML?.contains(#"<a href="https://example.com/?id=7">Example</a>"#) == true)
        #expect(cleanRes.cleanHTML?.contains("font-size:24px") == false)

        // Native RTF link extraction fallback
        let attr = NSMutableAttributedString(string: "Open Docs")
        attr.addAttribute(.link, value: URL(string: "https://apple.com/?utm_medium=rtf")!, range: NSRange(location: 5, length: 4))
        let rtfData = try? attr.data(from: NSRange(location: 0, length: attr.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        #expect(rtfData != nil)
        let rtfMD = processor.process(plainText: "Open Docs", sourceHTML: nil, sourceRTFData: rtfData, hadRichFormatting: true, config: mdConfig)
        #expect(rtfMD.outputText == "Open [Docs](https://apple.com/)")
    }

    @Test("Custom regex rules validate syntax, transform text, and respect large-text guardrail")
    func customRulesAndGuardrail() {
        #expect(PurePasteTextProcessor.validateRegex(#"\[\d+\]"#) == nil)
        #expect(PurePasteTextProcessor.validateRegex("[unclosed") != nil)

        let processor = PurePasteTextProcessor()
        var config = PurePasteConfig()
        config.customRules = [
            PurePasteCustomRule(name: "Strip citations", pattern: #"\[\d+\]"#, replacement: "", isRegex: true)
        ]

        let res = processor.process(plainText: "Fact[1] and detail[23].", config: config)
        #expect(res.outputText == "Fact and detail.")

        // Guardrail: above maxTransformCharacters skips heavy regex passes
        config.maxTransformCharacters = 1_024
        let huge = String(repeating: "a", count: 1_500) + "[1]"
        let hugeRes = processor.process(plainText: huge, config: config)
        #expect(hugeRes.outputText == huge)
    }

    @Test("Smart exceptions protect password managers, files/images, composite objects, and app filters")
    func smartExceptionsAndAppFilters() {
        var config = PurePasteConfig()
        config.ignorePasswordManagers = true
        config.ignoreNonTextContent = true
        config.ignoreCompositeObjects = true
        config.appFilterMode = .excludeListed
        config.appRules = [PurePasteAppRule(bundleIdentifier: "com.figma.Desktop", displayName: "Figma")]

        // nspasteboard.org ConcealedType
        #expect(PurePasteMonitor.shouldSkipClipboard(
            typeRawValues: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"],
            frontmostBundleID: "com.apple.Safari",
            config: config
        ))

        // Password manager bundle ID
        #expect(PurePasteMonitor.shouldSkipClipboard(
            typeRawValues: ["public.utf8-plain-text"],
            frontmostBundleID: "com.1password.1password",
            config: config
        ))

        // Image / file URL
        #expect(PurePasteMonitor.shouldSkipClipboard(
            typeRawValues: ["public.utf8-plain-text", "public.png"],
            frontmostBundleID: "com.apple.Safari",
            config: config
        ))

        // Composite spreadsheet / design object payload
        #expect(PurePasteMonitor.shouldSkipClipboard(
            typeRawValues: ["public.utf8-plain-text", "com.microsoft.Excel.Biff12"],
            frontmostBundleID: "com.microsoft.Excel",
            config: config
        ))

        // Excluded app in blacklist mode
        #expect(PurePasteMonitor.shouldSkipClipboard(
            typeRawValues: ["public.utf8-plain-text"],
            frontmostBundleID: "com.figma.Desktop",
            config: config
        ))

        // Normal browser copy should NOT be skipped
        #expect(!PurePasteMonitor.shouldSkipClipboard(
            typeRawValues: ["public.utf8-plain-text", "public.html"],
            frontmostBundleID: "com.apple.Safari",
            config: config
        ))

        // Include-only whitelist mode
        config.appFilterMode = .includeOnlyListed
        #expect(PurePasteMonitor.shouldSkipClipboard(
            typeRawValues: ["public.utf8-plain-text"],
            frontmostBundleID: "com.apple.Safari",
            config: config
        ))
        #expect(!PurePasteMonitor.shouldSkipClipboard(
            typeRawValues: ["public.utf8-plain-text"],
            frontmostBundleID: "com.figma.Desktop",
            config: config
        ))
    }

    @Test("PurePasteConfigStore persists and reloads configuration accurately")
    func configStorePersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("PurePasteTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let url = tempDir.appendingPathComponent("pure_paste.json")
        let store = PurePasteConfigStore(fileURL: url)
        var config = PurePasteConfig()
        config.isEnabled = true
        config.linkHandling = .convertToMarkdown
        config.customTrackingParameters = ["foo", "bar"]
        config.customRules = [PurePasteCustomRule(name: "Trim tag", pattern: "#tag", replacement: "")]

        store.save(config)

        let reloaded = PurePasteConfigStore(fileURL: url).load()
        #expect(reloaded == config)
    }
}
