import Foundation
import NeatMacCore
import Testing

@Suite("NeatMac v1.3 Enhancements Tests")
struct EnhancementsTests {

    private func makeTempDir() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("NeatMacEnhancements-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    @Test("CleanupHistoryStore persists records and computes cumulative freed bytes")
    func testCleanupHistoryPersistence() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("history.json")

        let store = CleanupHistoryStore(storageURL: file, maxRecords: 5)
        store.append(CleanupHistoryRecord(
            category: "系统垃圾",
            itemCount: 12,
            freedBytes: 500_000_000,
            modeTitle: "移到废纸篓",
            sampleItems: ["cache1.db", "log.txt"]
        ))
        store.append(CleanupHistoryRecord(
            category: "照片清理",
            itemCount: 4,
            freedBytes: 25_000_000,
            modeTitle: "最近删除",
            sampleItems: ["IMG_001.HEIC"]
        ))

        let reloaded = CleanupHistoryStore(storageURL: file, maxRecords: 5)
        #expect(reloaded.allRecords().count == 2)
        #expect(reloaded.totalFreedBytes == 525_000_000)
        #expect(reloaded.totalCleanedItems == 16)

        reloaded.clearAll()
        #expect(reloaded.allRecords().isEmpty)
    }

    @Test("StartupItemsScanner parses LaunchAgents, detects orphans, and protects Apple items")
    func testStartupItemsScanner() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeHome = dir.appendingPathComponent("Home", isDirectory: true)
        let userAgents = fakeHome.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let fakeSysLib = dir.appendingPathComponent("SysLib", isDirectory: true)
        try FileManager.default.createDirectory(at: userAgents, withIntermediateDirectories: true)

        let existingBin = dir.appendingPathComponent("MyApp.app/Contents/MacOS/helper")
        try FileManager.default.createDirectory(at: existingBin.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0x00]).write(to: existingBin)

        let activePlist: [String: Any] = [
            "Label": "com.acme.myapp.helper",
            "ProgramArguments": [existingBin.path, "--bg"],
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        let orphanPlist: [String: Any] = [
            "Label": "com.old.deletedapp.agent",
            "Program": "/Applications/NonExistent999.app/Contents/MacOS/agent",
            "Disabled": true
        ]
        let applePlist: [String: Any] = [
            "Label": "com.apple.system.agent",
            "Program": "/usr/bin/true"
        ]

        try PropertyListSerialization.data(fromPropertyList: activePlist, format: .xml, options: 0)
            .write(to: userAgents.appendingPathComponent("com.acme.myapp.helper.plist"))
        try PropertyListSerialization.data(fromPropertyList: orphanPlist, format: .xml, options: 0)
            .write(to: userAgents.appendingPathComponent("com.old.deletedapp.agent.plist"))
        try PropertyListSerialization.data(fromPropertyList: applePlist, format: .xml, options: 0)
            .write(to: userAgents.appendingPathComponent("com.apple.system.agent.plist"))

        let scanner = StartupItemsScanner(
            homeDirectory: fakeHome,
            systemLibraryDirectory: fakeSysLib,
            safetyPolicy: SafetyPolicy(homeDirectory: fakeHome)
        )
        let items = scanner.scanAll()
        #expect(items.count == 3)

        let active = items.first { $0.label == "com.acme.myapp.helper" }
        #expect(active?.displayName == "MyApp")
        #expect(active?.isEnabled == true)
        #expect(active?.isOrphaned == false)

        let orphan = items.first { $0.label == "com.old.deletedapp.agent" }
        #expect(orphan?.isEnabled == false)
        #expect(orphan?.isOrphaned == true)

        let apple = items.first { $0.label == "com.apple.system.agent" }
        #expect(apple?.isAppleProtected == true)
    }

    @Test("PhotoVisionLLMClient extracts token usage across all four protocols")
    func testTokenUsageExtraction() throws {
        let client = PhotoVisionLLMClient()

        let openAIData = try JSONSerialization.data(withJSONObject: [
            "usage": ["prompt_tokens": 1200, "completion_tokens": 180, "total_tokens": 1380]
        ])
        let openAIUsage = client.extractTokenUsage(from: openAIData, apiProtocol: .openAICompatible)
        #expect(openAIUsage?.totalTokens == 1380)

        let anthropicData = try JSONSerialization.data(withJSONObject: [
            "usage": ["input_tokens": 900, "output_tokens": 120]
        ])
        let anthropicUsage = client.extractTokenUsage(from: anthropicData, apiProtocol: .anthropic)
        #expect(anthropicUsage?.totalTokens == 1020)

        let geminiData = try JSONSerialization.data(withJSONObject: [
            "usageMetadata": ["promptTokenCount": 800, "candidatesTokenCount": 90, "totalTokenCount": 890]
        ])
        let geminiUsage = client.extractTokenUsage(from: geminiData, apiProtocol: .gemini)
        #expect(geminiUsage?.totalTokens == 890)

        let ollamaData = try JSONSerialization.data(withJSONObject: [
            "prompt_eval_count": 500, "eval_count": 75
        ])
        let ollamaUsage = client.extractTokenUsage(from: ollamaData, apiProtocol: .ollamaNative)
        #expect(ollamaUsage?.totalTokens == 575)
    }

    @Test("PhotoCleanerEngine estimates AI batch payload and cached group skips")
    func testAIBatchEstimate() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let cache = PhotoAnalysisCacheStore(storageURL: dir.appendingPathComponent("cache.json"))
        let engine = PhotoCleanerEngine(cacheStore: cache)
        let profile = VisionProviderPreset.openAI.makeProfile()

        let p1 = PhotoItem(id: "1", source: .localFolder, filename: "1.jpg", creationDate: Date(), pixelWidth: 4000, pixelHeight: 3000, fileSize: 2_000_000)
        let p2 = PhotoItem(id: "2", source: .localFolder, filename: "2.jpg", creationDate: Date(), pixelWidth: 4000, pixelHeight: 3000, fileSize: 2_000_000)
        let g1 = SimilarPhotoGroup(id: "g1", photos: [p1, p2], averageDistance: 0.2)
        let g2 = SimilarPhotoGroup(id: "g2", photos: [p1, p2], averageDistance: 0.2)

        cache.save(
            PhotoGroupAIResult(bestPhotoID: "1", summaryReason: "ok", evaluations: [:], modelUsed: profile.model),
            for: "g1",
            model: profile.model
        )

        let est = engine.estimateAIBatch(groups: [g1, g2], profile: profile, options: PhotoScanOptions())
        #expect(est.totalGroups == 2)
        #expect(est.cachedGroups == 1)
        #expect(est.pendingGroups == 1)
        #expect(est.pendingPhotoCount == 2)
        #expect(est.estimatedPromptTokens > 0)
    }

    @Test("L10n switches between Chinese and English cleanly")
    func testLocalizationSwitching() {
        let original = L10n.currentLanguage
        defer { L10n.currentLanguage = original }

        L10n.currentLanguage = .zhHans
        #expect(L10n.t("概览", "Overview") == "概览")

        L10n.currentLanguage = .english
        #expect(L10n.t("概览", "Overview") == "Overview")
    }
}
