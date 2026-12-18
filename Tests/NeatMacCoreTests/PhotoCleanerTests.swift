import CoreGraphics
import Foundation
import NeatMacCore
import Testing

@Suite("PhotoCleaner Tests")
struct PhotoCleanerTests {

    private func makeTempDir() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("NeatMacPhotoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    @Test("PhotoSimilarityEngine clusters within time window and splits large bursts")
    func testSimilarityClusteringAndSplitting() {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        // 5 burst photos taken 2 seconds apart + 2 unrelated photos taken 1 hour later
        let dates = [
            baseDate,
            baseDate.addingTimeInterval(2),
            baseDate.addingTimeInterval(4),
            baseDate.addingTimeInterval(6),
            baseDate.addingTimeInterval(8),
            baseDate.addingTimeInterval(3600),
            baseDate.addingTimeInterval(3605)
        ]

        let clusters = PhotoSimilarityEngine.clusterIndices(
            count: dates.count,
            dates: dates,
            distanceBetween: { i, j in
                if i < 5 && j < 5 { return 0.25 }
                if i >= 5 && j >= 5 { return 0.30 }
                return 0.90
            },
            threshold: 0.45,
            timeWindowSeconds: 60,
            maxGroupSize: 3
        )

        // First burst of 5 split with maxGroupSize=3 -> [0,1,2] and [3,4], plus [5,6]
        #expect(clusters.count == 3)
        #expect(clusters[0].indices == [0, 1, 2])
        #expect(clusters[1].indices == [3, 4])
        #expect(clusters[2].indices == [5, 6])
    }

    @Test("PhotoVisionLLMClient builds requests for OpenAI, Anthropic, Gemini, and Ollama")
    func testAllFourProtocolsBuildRequests() throws {
        let client = PhotoVisionLLMClient()
        let samplePayload = PhotoImagePayload(
            photoID: "ph://1",
            index: 1,
            filename: "IMG_0001.JPG",
            captureTimeText: "2026-01-01 12:00:00",
            resolutionText: "4032 × 3024",
            isFavorite: false,
            jpegData: Data([0xFF, 0xD8, 0xFF, 0xD9])
        )

        let openAI = VisionProviderPreset.openAI.makeProfile()
        let openAIReq = try client.buildVisionRequest(payloads: [samplePayload], profile: openAI, apiKey: "sk-test")
        #expect(openAIReq.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(openAIReq.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")

        let anthropic = VisionProviderPreset.anthropicNative.makeProfile()
        let anthropicReq = try client.buildVisionRequest(payloads: [samplePayload], profile: anthropic, apiKey: "ant-key")
        #expect(anthropicReq.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(anthropicReq.value(forHTTPHeaderField: "x-api-key") == "ant-key")
        #expect(anthropicReq.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")

        let gemini = VisionProviderPreset.geminiNative.makeProfile()
        let geminiReq = try client.buildVisionRequest(payloads: [samplePayload], profile: gemini, apiKey: "gem-key")
        #expect(geminiReq.url?.absoluteString.contains("models/gemini-2.5-flash:generateContent?key=gem-key") == true)

        let ollama = VisionProviderPreset.ollamaLocal.makeProfile()
        let ollamaReq = try client.buildVisionRequest(payloads: [samplePayload], profile: ollama, apiKey: "")
        #expect(ollamaReq.url?.absoluteString == "http://127.0.0.1:11434/api/chat")
    }

    @Test("PhotoVisionLLMClient extracts text across protocols and parses fenced JSON")
    func testResponseExtractionAndJSONParsing() throws {
        let client = PhotoVisionLLMClient()
        let fencedJSON = """
        ```json
        {
          "best_index": 2,
          "reason": "第2张人物笑容最自然、双眼睁开且对焦清晰。",
          "scores": [
            {"index": 1, "score": 64, "note": "轻微闭眼", "issues": ["闭眼"]},
            {"index": 2, "score": 95, "note": "表情自然清晰", "issues": []}
          ]
        }
        ```
        """

        // OpenAI envelope
        let openAIData = try JSONSerialization.data(withJSONObject: [
            "choices": [["message": ["content": fencedJSON]]]
        ])
        let openAIText = try client.extractAssistantText(from: openAIData, apiProtocol: .openAICompatible)
        #expect(openAIText.contains("\"best_index\": 2"))

        // Anthropic envelope
        let anthropicData = try JSONSerialization.data(withJSONObject: [
            "content": [["type": "text", "text": fencedJSON]]
        ])
        let anthropicText = try client.extractAssistantText(from: anthropicData, apiProtocol: .anthropic)
        #expect(anthropicText.contains("\"best_index\": 2"))

        // Gemini envelope
        let geminiData = try JSONSerialization.data(withJSONObject: [
            "candidates": [["content": ["parts": [["text": fencedJSON]]]]]
        ])
        let geminiText = try client.extractAssistantText(from: geminiData, apiProtocol: .gemini)
        #expect(geminiText.contains("\"best_index\": 2"))

        // Ollama envelope
        let ollamaData = try JSONSerialization.data(withJSONObject: [
            "message": ["content": fencedJSON]
        ])
        let ollamaText = try client.extractAssistantText(from: ollamaData, apiProtocol: .ollamaNative)
        #expect(ollamaText.contains("\"best_index\": 2"))

        let payloads = [
            PhotoImagePayload(photoID: "p1", index: 1, filename: "1.jpg", captureTimeText: "", resolutionText: "", isFavorite: false, jpegData: Data()),
            PhotoImagePayload(photoID: "p2", index: 2, filename: "2.jpg", captureTimeText: "", resolutionText: "", isFavorite: false, jpegData: Data())
        ]
        let parsed = try client.parseEvaluationJSON(rawText: openAIText, payloads: payloads, modelUsed: "gpt-4o-mini")
        #expect(parsed.bestPhotoID == "p2")
        #expect(parsed.evaluations["p1"]?.issues == ["闭眼"])
        #expect(parsed.evaluations["p2"]?.score == 95)
    }

    @Test("PhotoAnalysisCacheStore persists results by groupID and model")
    func testAnalysisCacheStore() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cacheURL = dir.appendingPathComponent("cache.json")

        let store = PhotoAnalysisCacheStore(storageURL: cacheURL)
        let result = PhotoGroupAIResult(
            bestPhotoID: "ph://best",
            summaryReason: "表情最佳",
            evaluations: ["ph://best": PhotoEvaluationItem(photoID: "ph://best", score: 92, note: "清晰")],
            modelUsed: "gemini-2.5-flash"
        )
        store.save(result, for: "pg-abc", model: "gemini-2.5-flash")

        let reloaded = PhotoAnalysisCacheStore(storageURL: cacheURL)
        #expect(reloaded.result(for: "pg-abc", model: "gemini-2.5-flash")?.bestPhotoID == "ph://best")
        #expect(reloaded.result(for: "pg-abc", model: "gpt-4o-mini") == nil)
    }

    @Test("SimilarPhotoGroup local heuristic prefers favorite then sharpness")
    func testGroupLocalBestHeuristic() {
        let now = Date()
        let blurry = PhotoItem(id: "a", source: .localFolder, filename: "a.jpg", creationDate: now, pixelWidth: 4000, pixelHeight: 3000, fileSize: 3_000_000, isFavorite: false, sharpnessScore: 40)
        let sharp = PhotoItem(id: "b", source: .localFolder, filename: "b.jpg", creationDate: now, pixelWidth: 4000, pixelHeight: 3000, fileSize: 3_200_000, isFavorite: false, sharpnessScore: 220)
        let group = SimilarPhotoGroup(id: SimilarPhotoGroup.stableGroupID(for: ["a", "b"]), photos: [blurry, sharp], averageDistance: 0.2)

        #expect(group.recommendedBestID == "b")
        #expect(group.reclaimableBytes == 3_000_000)
    }

    @Test("PhotoScanOptions analysisResolutionPreset updates pixel dimension and JPEG quality")
    func testAnalysisResolutionPreset() {
        var options = PhotoScanOptions()
        #expect(options.analysisResolutionPreset == .economy)
        #expect(options.analysisMaxPixelDimension == 768)

        options.analysisResolutionPreset = .standard
        #expect(options.analysisMaxPixelDimension == 1280)
        #expect(options.analysisJPEGQuality == 0.82)

        options.analysisResolutionPreset = .original
        #expect(options.analysisMaxPixelDimension == 0)
        #expect(options.analysisJPEGQuality == 0.90)
        #expect(PhotoAnalysisResolutionPreset.closest(to: 0) == .original)
    }

    @Test("PhotoGroupAIResult marks low confidence when top two scores differ by less than 5 points")
    func testLowConfidenceMarginDetection() {
        let closeResult = PhotoGroupAIResult(
            bestPhotoID: "p1",
            summaryReason: "两张都很自然",
            evaluations: [
                "p1": PhotoEvaluationItem(photoID: "p1", score: 88, note: "略好"),
                "p2": PhotoEvaluationItem(photoID: "p2", score: 85, note: "很接近"),
                "p3": PhotoEvaluationItem(photoID: "p3", score: 62, note: "闭眼")
            ],
            modelUsed: "gpt-4o-mini"
        )
        #expect(closeResult.topScoreMargin == 3)
        #expect(closeResult.isLowConfidence == true)

        let clearResult = PhotoGroupAIResult(
            bestPhotoID: "p1",
            summaryReason: "第一张明显更好",
            evaluations: [
                "p1": PhotoEvaluationItem(photoID: "p1", score: 92, note: "清晰自然"),
                "p2": PhotoEvaluationItem(photoID: "p2", score: 80, note: "轻微模糊")
            ],
            modelUsed: "gpt-4o-mini"
        )
        #expect(clearResult.topScoreMargin == 12)
        #expect(clearResult.isLowConfidence == false)
    }

    @Test("PhotoImageLoader ROI sharpness prioritizes face region over background")
    func testFaceROISharpnessPrioritization() throws {
        // Create a 128x128 grayscale image: top-left (Vision bottom-left y: 0.5..1.0) is crisp checkerboard,
        // bottom-right (Vision bottom-left y: 0.0..0.5) is flat mid-gray.
        let size = 128
        var pixels = [UInt8](repeating: 128, count: size * size)
        for y in 0..<(size / 2) {
            for x in 0..<(size / 2) {
                pixels[y * size + x] = ((x + y) % 2 == 0) ? 240 : 16
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceGray()
        let cgImage: CGImage = try pixels.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: size,
                      height: size,
                      bitsPerComponent: 8,
                      bytesPerRow: size,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ),
                  let image = ctx.makeImage() else {
                throw NSError(domain: "PhotoCleanerTests", code: 1)
            }
            return image
        }

        // Vision normalized coordinates have bottom-left origin:
        // top-left quadrant -> x: 0..0.5, y: 0.5..1.0 (sharp checkerboard)
        // bottom-right quadrant -> x: 0.5..1.0, y: 0.0..0.5 (flat smooth)
        let sharpFaceROI = CGRect(x: 0.05, y: 0.55, width: 0.4, height: 0.4)
        let blurryFaceROI = CGRect(x: 0.55, y: 0.05, width: 0.4, height: 0.4)

        let sharpScore = PhotoImageLoader.computeSharpnessScore(cgImage: cgImage, normalizedROIs: [sharpFaceROI])
        let blurryScore = PhotoImageLoader.computeSharpnessScore(cgImage: cgImage, normalizedROIs: [blurryFaceROI])

        #expect(sharpScore > 1000)
        #expect(blurryScore < 10)
        #expect(sharpScore > blurryScore * 100)
    }

    @Test("PhotoVisionLLMClient supports MiniMax Anthropic thinking responses, 8192 max_tokens, and base URL normalization")
    func testMiniMaxAnthropicCompatibility() throws {
        let client = PhotoVisionLLMClient()
        let payload = PhotoImagePayload(
            photoID: "p1",
            index: 1,
            filename: "IMG_1.JPG",
            captureTimeText: "2026-12-18 10:00:00",
            resolutionText: "4032 × 3024",
            isFavorite: false,
            jpegData: Data([0xFF, 0xD8, 0xFF, 0xD9])
        )

        // Base URL without /v1 should normalize to /v1/messages, use max_tokens = 8192, and include output_config.effort
        let miniMaxShort = PhotoAIProfile(
            name: "MiniMax",
            apiProtocol: .anthropic,
            baseURL: "https://api.minimax.cn/anthropic",
            model: "MiniMax-M4",
            thinkingEffort: .low
        )
        let req = try client.buildVisionRequest(payloads: [payload], profile: miniMaxShort, apiKey: "mm-key")
        #expect(req.url?.absoluteString == "https://api.minimax.cn/anthropic/v1/messages")
        let bodyDict = try JSONSerialization.jsonObject(with: try #require(req.httpBody)) as? [String: Any]
        #expect(bodyDict?["max_tokens"] as? Int == 8192)
        let outputConfig = bodyDict?["output_config"] as? [String: Any]
        #expect(outputConfig?["effort"] as? String == "low")

        // OpenAI, Gemini, and Ollama thinking effort payload mapping
        let oaiReq = try client.buildVisionRequest(
            payloads: [payload],
            profile: PhotoAIProfile(name: "OAI", apiProtocol: .openAICompatible, baseURL: "https://api.openai.com/v1", model: "o4-mini", thinkingEffort: .medium),
            apiKey: "sk-1"
        )
        let oaiBody = try JSONSerialization.jsonObject(with: try #require(oaiReq.httpBody)) as? [String: Any]
        #expect(oaiBody?["reasoning_effort"] as? String == "medium")

        let gemReq = try client.buildVisionRequest(
            payloads: [payload],
            profile: PhotoAIProfile(name: "Gem", apiProtocol: .gemini, baseURL: "https://generativelanguage.googleapis.com/v1beta", model: "gemini-2.5-flash", thinkingEffort: .high),
            apiKey: "gm-1"
        )
        let gemBody = try JSONSerialization.jsonObject(with: try #require(gemReq.httpBody)) as? [String: Any]
        let gemGenCfg = gemBody?["generationConfig"] as? [String: Any]
        let gemThinkCfg = gemGenCfg?["thinkingConfig"] as? [String: Any]
        #expect(gemThinkCfg?["thinkingBudget"] as? Int == 4096)

        let ollamaReq = try client.buildVisionRequest(
            payloads: [payload],
            profile: PhotoAIProfile(name: "Ollama", apiProtocol: .ollamaNative, baseURL: "http://127.0.0.1:11434", model: "qwen3-vl", thinkingEffort: .low),
            apiKey: ""
        )
        let ollamaBody = try JSONSerialization.jsonObject(with: try #require(ollamaReq.httpBody)) as? [String: Any]
        #expect(ollamaBody?["think"] as? Bool == true)

        // DashScope (Qwen) -> enable_thinking + thinking_budget
        let qwenReq = try client.buildVisionRequest(
            payloads: [payload],
            profile: PhotoAIProfile(name: "Qwen", apiProtocol: .openAICompatible, baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1", model: "qwen-vl-plus", thinkingEffort: .medium),
            apiKey: "ds-1"
        )
        let qwenBody = try JSONSerialization.jsonObject(with: try #require(qwenReq.httpBody)) as? [String: Any]
        #expect(qwenBody?["enable_thinking"] as? Bool == true)
        #expect(qwenBody?["thinking_budget"] as? Int == 2048)

        // Zhipu GLM -> thinking: { type: disabled }
        let zhipuReq = try client.buildVisionRequest(
            payloads: [payload],
            profile: VisionProviderPreset.zhipuGLM.makeProfile(),
            apiKey: "zp-1"
        )
        let zhipuBody = try JSONSerialization.jsonObject(with: try #require(zhipuReq.httpBody)) as? [String: Any]
        let zhipuThink = zhipuBody?["thinking"] as? [String: Any]
        #expect(zhipuThink?["type"] as? String == "disabled")

        // OpenRouter -> reasoning: { effort: low }
        let orReq = try client.buildVisionRequest(
            payloads: [payload],
            profile: VisionProviderPreset.openRouter.makeProfile(),
            apiKey: "or-1"
        )
        let orBody = try JSONSerialization.jsonObject(with: try #require(orReq.httpBody)) as? [String: Any]
        let orReasoning = orBody?["reasoning"] as? [String: Any]
        #expect(orReasoning?["effort"] as? String == "low")

        // Thinking + text blocks should extract only the text block
        let thinkingAndText = Data(#"""
        {
          "content": [
            { "type": "thinking", "thinking": "Let me compare the eyes..." },
            { "type": "text", "text": "{\"best_index\":1,\"reason\":\"清晰自然\",\"scores\":[{\"index\":1,\"score\":90,\"note\":\"好\",\"issues\":[]}]}" }
          ],
          "stop_reason": "end_turn"
        }
        """#.utf8)
        let extracted = try client.extractAssistantText(from: thinkingAndText, apiProtocol: .anthropic)
        #expect(extracted.contains("\"best_index\":1"))

        // Truncated thinking-only response should surface clear max_tokens diagnostic
        let thinkingOnly = Data(#"""
        {
          "content": [{ "type": "thinking", "thinking": "Still thinking..." }],
          "stop_reason": "max_tokens"
        }
        """#.utf8)
        do {
            _ = try client.extractAssistantText(from: thinkingOnly, apiProtocol: .anthropic)
            Issue.record("Expected invalidResponseFormat for thinking-only truncated response")
        } catch {
            #expect(error.localizedDescription.contains("max_tokens"))
        }

        // MiniMax base_resp error envelope with HTTP 200 should surface status_msg
        let baseRespErr = Data(#"{"base_resp":{"status_code":1004,"status_msg":"invalid api key"}}"#.utf8)
        do {
            _ = try client.extractAssistantText(from: baseRespErr, apiProtocol: .anthropic)
            Issue.record("Expected invalidResponseFormat for MiniMax base_resp error")
        } catch {
            #expect(error.localizedDescription.contains("invalid api key"))
        }
    }

    @Test("PhotoVisionLLMClient builds list-models requests and parses model lists across all protocols")
    func testFetchModelListAcrossProtocols() throws {
        let client = PhotoVisionLLMClient()

        let oaiReq = try client.buildListModelsRequest(
            profile: PhotoAIProfile(name: "OAI", apiProtocol: .openAICompatible, baseURL: "https://api.openai.com/v1/chat/completions", model: "gpt-4o-mini"),
            apiKey: "sk-1"
        )
        #expect(oaiReq.url?.absoluteString == "https://api.openai.com/v1/models")
        #expect(oaiReq.value(forHTTPHeaderField: "Authorization") == "Bearer sk-1")

        let anthReq = try client.buildListModelsRequest(
            profile: PhotoAIProfile(name: "MM", apiProtocol: .anthropic, baseURL: "https://api.minimax.cn/anthropic/v1/messages", model: "MiniMax-M4"),
            apiKey: "mm-1"
        )
        #expect(anthReq.url?.absoluteString == "https://api.minimax.cn/anthropic/v1/models")
        #expect(anthReq.value(forHTTPHeaderField: "x-api-key") == "mm-1")

        let gemReq = try client.buildListModelsRequest(
            profile: VisionProviderPreset.geminiNative.makeProfile(),
            apiKey: "gm-1"
        )
        #expect(gemReq.url?.absoluteString.contains("generativelanguage.googleapis.com/v1beta/models?key=gm-1") == true)

        let ollamaReq = try client.buildListModelsRequest(
            profile: VisionProviderPreset.ollamaLocal.makeProfile(),
            apiKey: ""
        )
        #expect(ollamaReq.url?.absoluteString == "http://127.0.0.1:11434/api/tags")

        let oaiModels = try client.parseModelListResponse(
            from: Data(#"{"data":[{"id":"gpt-4o"},{"id":"gpt-4o-mini"}]}"#.utf8),
            apiProtocol: .openAICompatible
        )
        #expect(oaiModels == ["gpt-4o", "gpt-4o-mini"])

        let gemModels = try client.parseModelListResponse(
            from: Data(#"{"models":[{"name":"models/gemini-2.5-flash","supportedGenerationMethods":["generateContent"]},{"name":"models/embedding-001","supportedGenerationMethods":["embedContent"]}]}"#.utf8),
            apiProtocol: .gemini
        )
        #expect(gemModels == ["gemini-2.5-flash"])

        let ollamaModels = try client.parseModelListResponse(
            from: Data(#"{"models":[{"name":"qwen2.5vl:7b"},{"name":"llava:13b"}]}"#.utf8),
            apiProtocol: .ollamaNative
        )
        #expect(ollamaModels == ["llava:13b", "qwen2.5vl:7b"])

        // Provider detection, supported protocol filtering, and Base URL auto-sync
        #expect(VisionProviderPreset.miniMax.rawValue == "MiniMax")
        #expect(VisionProviderPreset.miniMax.supportedProtocols == [.anthropic, .openAICompatible])
        #expect(VisionProviderPreset.miniMax.baseURL(for: .openAICompatible, currentURL: "https://api.minimax.cn/anthropic") == "https://api.minimax.cn/v1")
        #expect(VisionProviderPreset.miniMax.baseURL(for: .anthropic, currentURL: "https://api.minimax.cn/v1") == "https://api.minimax.cn/anthropic")
        #expect(VisionProviderPreset.qwenVL.baseURL(for: .anthropic) == "https://dashscope.aliyuncs.com/apps/anthropic")
        #expect(VisionProviderPreset.zhipuGLM.baseURL(for: .anthropic) == "https://open.bigmodel.cn/api/anthropic")
        #expect(VisionProviderPreset.openRouter.baseURL(for: .anthropic) == "https://openrouter.ai/api")
        #expect(VisionProviderPreset.siliconFlow.baseURL(for: .anthropic) == "https://api.siliconflow.cn")
        #expect(VisionProviderPreset.geminiNative.supportedProtocols == [.gemini, .openAICompatible])
        #expect(VisionProviderPreset.ollamaLocal.supportedProtocols == [.ollamaNative, .openAICompatible])
    }
}
