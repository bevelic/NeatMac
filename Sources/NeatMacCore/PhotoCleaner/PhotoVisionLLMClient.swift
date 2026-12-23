import Foundation

public struct PhotoImagePayload: Sendable {
    public let photoID: String
    public let index: Int // 1-based index shown to the model
    public let filename: String
    public let captureTimeText: String
    public let resolutionText: String
    public let isFavorite: Bool
    public let jpegData: Data

    public init(
        photoID: String,
        index: Int,
        filename: String,
        captureTimeText: String,
        resolutionText: String,
        isFavorite: Bool,
        jpegData: Data
    ) {
        self.photoID = photoID
        self.index = index
        self.filename = filename
        self.captureTimeText = captureTimeText
        self.resolutionText = resolutionText
        self.isFavorite = isFavorite
        self.jpegData = jpegData
    }
}

public enum PhotoVisionLLMError: LocalizedError, Sendable {
    case invalidBaseURL(String)
    case missingAPIKey(String)
    case emptyImageSet
    case httpError(statusCode: Int, message: String)
    case invalidResponseFormat(String)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL(let url):
            return "模型接口地址无效（\(url)），请在模型设置中检查地址格式。"
        case .missingAPIKey(let name):
            return "「\(name)」未配置 API Key，请在模型设置中填写。"
        case .emptyImageSet:
            return "当前分组没有可分析的图片。"
        case .httpError(let code, let message):
            return "模型请求失败（HTTP \(code)）：\(message)"
        case .invalidResponseFormat(let detail):
            return "无法解析模型返回内容：\(detail)"
        }
    }
}

public final class PhotoVisionLLMClient: @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - Public API

    public func testConnection(profile: PhotoAIProfile, apiKey: String) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if profile.apiProtocol.requiresAPIKey && !profile.isLocalEndpoint && trimmedKey.isEmpty {
            throw PhotoVisionLLMError.missingAPIKey(profile.name)
        }

        let request = try buildTextPingRequest(profile: profile, apiKey: trimmedKey)
        let (data, response) = try await session.data(for: request)
        try validateHTTPResponse(response: response, data: data)
        let text = try extractAssistantText(from: data, apiProtocol: profile.apiProtocol)
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "连接成功" : "连接成功（模型回复：\(cleaned.prefix(40))）"
    }

    public func fetchAvailableModels(
        profile: PhotoAIProfile,
        apiKey: String
    ) async throws -> [String] {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if profile.apiProtocol.requiresAPIKey && !profile.isLocalEndpoint && trimmedKey.isEmpty {
            throw PhotoVisionLLMError.missingAPIKey(profile.name)
        }

        let request = try buildListModelsRequest(profile: profile, apiKey: trimmedKey)
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse,
           (http.statusCode == 404 || http.statusCode == 405),
           profile.baseURL.lowercased().contains("minimax") {
            return ["MiniMax-M4", "MiniMax-M4-Highspeed", "MiniMax-M3.1-Flash", "MiniMax-M3"]
        }
        try validateHTTPResponse(response: response, data: data)
        return try parseModelListResponse(from: data, apiProtocol: profile.apiProtocol)
    }

    public func buildListModelsRequest(
        profile: PhotoAIProfile,
        apiKey: String
    ) throws -> URLRequest {
        let cleaned = profile.baseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        switch profile.apiProtocol {
        case .openAICompatible:
            let base = cleaned.hasSuffix("/chat/completions")
                ? String(cleaned.dropLast("/chat/completions".count))
                : cleaned
            let url = try resolveEndpoint(baseURL: base, suffix: "/models")
            var req = URLRequest(url: url, timeoutInterval: 20)
            req.httpMethod = "GET"
            if !apiKey.isEmpty {
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            return req

        case .anthropic:
            let base = cleaned.hasSuffix("/messages")
                ? String(cleaned.dropLast("/messages".count))
                : cleaned
            let fullString = base.hasSuffix("/v1") ? (base + "/models") : (base + "/v1/models")
            guard let url = URL(string: fullString), url.scheme != nil, url.host != nil else {
                throw PhotoVisionLLMError.invalidBaseURL(profile.baseURL)
            }
            var req = URLRequest(url: url, timeoutInterval: 20)
            req.httpMethod = "GET"
            req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            return req

        case .gemini:
            let encodedKey = apiKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? apiKey
            let urlString = "\(cleaned)/models?key=\(encodedKey)&pageSize=100"
            guard let url = URL(string: urlString), url.scheme != nil, url.host != nil else {
                throw PhotoVisionLLMError.invalidBaseURL(profile.baseURL)
            }
            var req = URLRequest(url: url, timeoutInterval: 20)
            req.httpMethod = "GET"
            return req

        case .ollamaNative:
            var base = cleaned
            for suffix in ["/api/chat", "/api/generate", "/api/tags"] {
                if base.hasSuffix(suffix) {
                    base = String(base.dropLast(suffix.count))
                    break
                }
            }
            let url = try resolveEndpoint(baseURL: base, suffix: "/api/tags")
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "GET"
            return req
        }
    }

    public func parseModelListResponse(from data: Data, apiProtocol: VisionAPIProtocol) throws -> [String] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PhotoVisionLLMError.invalidResponseFormat("模型列表响应不是有效的 JSON 对象")
        }

        if let errObj = root["error"] as? [String: Any],
           let errMsg = errObj["message"] as? String, !errMsg.isEmpty {
            throw PhotoVisionLLMError.invalidResponseFormat("获取模型列表失败：\(errMsg)")
        }

        var ids: [String] = []
        switch apiProtocol {
        case .openAICompatible, .anthropic:
            if let dataList = root["data"] as? [[String: Any]] {
                ids = dataList.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
            } else if let modelList = root["models"] as? [[String: Any]] {
                ids = modelList.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
            }

        case .gemini:
            if let modelList = root["models"] as? [[String: Any]] {
                ids = modelList.compactMap { item -> String? in
                    if let methods = item["supportedGenerationMethods"] as? [String],
                       !methods.contains("generateContent") {
                        return nil
                    }
                    guard let rawName = item["name"] as? String else { return nil }
                    return rawName.hasPrefix("models/") ? String(rawName.dropFirst("models/".count)) : rawName
                }
            }

        case .ollamaNative:
            if let modelList = root["models"] as? [[String: Any]] {
                ids = modelList.compactMap { ($0["name"] as? String) ?? ($0["model"] as? String) }
            }
        }

        let uniqueSorted = Array(Set(ids.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        guard !uniqueSorted.isEmpty else {
            throw PhotoVisionLLMError.invalidResponseFormat("服务端返回了空的模型列表")
        }
        return uniqueSorted
    }

    public func evaluateGroup(
        payloads: [PhotoImagePayload],
        profile: PhotoAIProfile,
        apiKey: String
    ) async throws -> PhotoGroupAIResult {
        guard !payloads.isEmpty else {
            throw PhotoVisionLLMError.emptyImageSet
        }

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if profile.apiProtocol.requiresAPIKey && !profile.isLocalEndpoint && trimmedKey.isEmpty {
            throw PhotoVisionLLMError.missingAPIKey(profile.name)
        }

        let request = try buildVisionRequest(payloads: payloads, profile: profile, apiKey: trimmedKey)

        // Retry transient 429 / 5xx up to 2 times with exponential backoff
        var lastError: Error?
        for attempt in 0..<3 {
            try Task.checkCancellation()
            do {
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse,
                   (http.statusCode == 429 || (500...599).contains(http.statusCode)),
                   attempt < 2 {
                    let delayNs = UInt64(pow(2.0, Double(attempt)) * 1_200_000_000)
                    try await Task.sleep(nanoseconds: delayNs)
                    continue
                }
                try validateHTTPResponse(response: response, data: data)
                let content = try extractAssistantText(from: data, apiProtocol: profile.apiProtocol)
                let usage = extractTokenUsage(from: data, apiProtocol: profile.apiProtocol)
                return try parseEvaluationJSON(
                    rawText: content,
                    payloads: payloads,
                    modelUsed: profile.model,
                    tokenUsage: usage
                )
            } catch {
                lastError = error
                if error is CancellationError { throw error }
                if attempt < 2, let urlError = error as? URLError,
                   [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(urlError.code) {
                    let delayNs = UInt64(pow(2.0, Double(attempt)) * 1_000_000_000)
                    try await Task.sleep(nanoseconds: delayNs)
                    continue
                }
                throw error
            }
        }

        throw lastError ?? PhotoVisionLLMError.invalidResponseFormat("未知网络错误")
    }

    // MARK: - Prompt Builder

    public static func buildInstructionPrompt(payloads: [PhotoImagePayload], customPrompt: String) -> String {
        let metaLines = payloads.map { item -> String in
            let fav = item.isFavorite ? "，用户已收藏" : ""
            return "照片 \(item.index)：\(item.filename)（\(item.resolutionText)，拍摄于 \(item.captureTimeText)\(fav)）"
        }.joined(separator: "\n")

        let preference = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? PhotoAIProfile.defaultCustomPrompt
            : customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)

        return """
你是一位专业的人像与摄影选片师。下面按顺序提供了 \(payloads.count) 张场景相似的照片（依次编号为 1 到 \(payloads.count)）：
\(metaLines)

评选标准：
\(preference)

请仔细对比每一张照片的表情细节（是否闭眼、半睁眼、嘴型自然度、眼神方向）、主体清晰度（有无运动模糊或脱焦）、构图与曝光，选出唯一最值得保留的 1 张最佳照片。

请严格只输出一个 JSON 对象，不要包含任何额外的 Markdown 说明文字，格式如下：
{
  "best_index": 1,
  "reason": "用简洁中文说明为什么第1张最佳，并指出其他照片的主要差距（不超过60字）",
  "scores": [
    {
      "index": 1,
      "score": 92,
      "note": "简短评价（不超过16字）",
      "issues": ["若无明显缺陷则为空数组"]
    }
  ]
}
"""
    }

    // MARK: - Request Builders

    public func buildVisionRequest(
        payloads: [PhotoImagePayload],
        profile: PhotoAIProfile,
        apiKey: String
    ) throws -> URLRequest {
        let prompt = Self.buildInstructionPrompt(payloads: payloads, customPrompt: profile.customPrompt)

        switch profile.apiProtocol {
        case .openAICompatible:
            let url = try resolveEndpoint(baseURL: profile.baseURL, suffix: "/chat/completions")
            var req = URLRequest(url: url, timeoutInterval: profile.timeoutSeconds)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !apiKey.isEmpty {
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }

            var contentParts: [[String: Any]] = [
                ["type": "text", "text": prompt]
            ]
            for item in payloads {
                let b64 = item.jpegData.base64EncodedString()
                contentParts.append([
                    "type": "image_url",
                    "image_url": [
                        "url": "data:image/jpeg;base64,\(b64)",
                        "detail": "high"
                    ]
                ])
            }

            var body: [String: Any] = [
                "model": profile.model,
                "temperature": 0.1,
                "messages": [
                    [
                        "role": "user",
                        "content": contentParts
                    ]
                ]
            ]
            Self.applyOpenAIThinkingEffort(profile.thinkingEffort, baseURL: profile.baseURL, to: &body)
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .anthropic:
            let url = try resolveAnthropicEndpoint(baseURL: profile.baseURL)
            var req = URLRequest(url: url, timeoutInterval: profile.timeoutSeconds)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

            var contentBlocks: [[String: Any]] = []
            for item in payloads {
                contentBlocks.append(["type": "text", "text": "照片 \(item.index)："])
                contentBlocks.append([
                    "type": "image",
                    "source": [
                        "type": "base64",
                        "media_type": "image/jpeg",
                        "data": item.jpegData.base64EncodedString()
                    ]
                ])
            }
            contentBlocks.append(["type": "text", "text": prompt])

            // Use 8192 max_tokens so reasoning/thinking models (e.g. MiniMax-M4, Claude extended thinking)
            // have enough budget for both thinking blocks and the final JSON text block.
            var body: [String: Any] = [
                "model": profile.model,
                "max_tokens": 8192,
                "temperature": 0.1,
                "messages": [
                    [
                        "role": "user",
                        "content": contentBlocks
                    ]
                ]
            ]
            Self.applyAnthropicThinkingEffort(profile.thinkingEffort, baseURL: profile.baseURL, to: &body)
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .gemini:
            let cleanBase = profile.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let modelPath = profile.model.hasPrefix("models/") ? profile.model : "models/\(profile.model)"
            let urlString = "\(cleanBase)/\(modelPath):generateContent?key=\(apiKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? apiKey)"
            guard let url = URL(string: urlString), url.scheme != nil, url.host != nil else {
                throw PhotoVisionLLMError.invalidBaseURL(profile.baseURL)
            }
            var req = URLRequest(url: url, timeoutInterval: profile.timeoutSeconds)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")

            var parts: [[String: Any]] = [["text": prompt]]
            for item in payloads {
                parts.append(["text": "照片 \(item.index)"])
                parts.append([
                    "inlineData": [
                        "mimeType": "image/jpeg",
                        "data": item.jpegData.base64EncodedString()
                    ]
                ])
            }

            var generationConfig: [String: Any] = [
                "temperature": 0.1,
                "responseMimeType": "application/json"
            ]
            if let budget = profile.thinkingEffort.thinkingTokenBudget {
                generationConfig["thinkingConfig"] = ["thinkingBudget": budget]
            }
            let body: [String: Any] = [
                "contents": [
                    [
                        "role": "user",
                        "parts": parts
                    ]
                ],
                "generationConfig": generationConfig
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .ollamaNative:
            let url = try resolveEndpoint(baseURL: profile.baseURL, suffix: "/api/chat")
            var req = URLRequest(url: url, timeoutInterval: profile.timeoutSeconds)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let images = payloads.map { $0.jpegData.base64EncodedString() }
            var body: [String: Any] = [
                "model": profile.model,
                "stream": false,
                "format": "json",
                "options": [
                    "temperature": 0.1
                ],
                "messages": [
                    [
                        "role": "user",
                        "content": prompt,
                        "images": images
                    ]
                ]
            ]
            if profile.thinkingEffort == .off {
                body["think"] = false
            } else if profile.thinkingEffort != .default {
                body["think"] = true
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req
        }
    }

    private func buildTextPingRequest(profile: PhotoAIProfile, apiKey: String) throws -> URLRequest {
        let pingPrompt = "请只回复 OK"

        switch profile.apiProtocol {
        case .openAICompatible:
            let url = try resolveEndpoint(baseURL: profile.baseURL, suffix: "/chat/completions")
            var req = URLRequest(url: url, timeoutInterval: min(30, profile.timeoutSeconds))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !apiKey.isEmpty {
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            var body: [String: Any] = [
                "model": profile.model,
                "max_tokens": 512,
                "messages": [["role": "user", "content": pingPrompt]]
            ]
            if profile.baseURL.lowercased().contains("minimax") {
                body["output_config"] = ["effort": "low"]
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .anthropic:
            let url = try resolveAnthropicEndpoint(baseURL: profile.baseURL)
            var req = URLRequest(url: url, timeoutInterval: min(30, profile.timeoutSeconds))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            var body: [String: Any] = [
                "model": profile.model,
                "max_tokens": 512,
                "messages": [["role": "user", "content": pingPrompt]]
            ]
            if profile.baseURL.lowercased().contains("minimax") {
                body["output_config"] = ["effort": "low"]
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .gemini:
            let cleanBase = profile.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let modelPath = profile.model.hasPrefix("models/") ? profile.model : "models/\(profile.model)"
            let urlString = "\(cleanBase)/\(modelPath):generateContent?key=\(apiKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? apiKey)"
            guard let url = URL(string: urlString), url.scheme != nil, url.host != nil else {
                throw PhotoVisionLLMError.invalidBaseURL(profile.baseURL)
            }
            var req = URLRequest(url: url, timeoutInterval: min(30, profile.timeoutSeconds))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = [
                "contents": [["role": "user", "parts": [["text": pingPrompt]]]]
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .ollamaNative:
            let url = try resolveEndpoint(baseURL: profile.baseURL, suffix: "/api/chat")
            var req = URLRequest(url: url, timeoutInterval: min(30, profile.timeoutSeconds))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = [
                "model": profile.model,
                "stream": false,
                "messages": [["role": "user", "content": pingPrompt]]
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req
        }
    }

    private static func applyOpenAIThinkingEffort(
        _ effort: PhotoAIThinkingEffort,
        baseURL: String,
        to body: inout [String: Any]
    ) {
        guard effort != .default else { return }
        let lower = baseURL.lowercased()

        if lower.contains("dashscope") || lower.contains("siliconflow") {
            if effort == .off {
                body["enable_thinking"] = false
            } else {
                body["enable_thinking"] = true
                if let budget = effort.thinkingTokenBudget {
                    body["thinking_budget"] = budget
                }
            }
        } else if lower.contains("bigmodel.cn") || lower.contains("z.ai") {
            body["thinking"] = ["type": effort == .off ? "disabled" : "enabled"]
        } else if lower.contains("openrouter.ai") {
            if let orEffort = effort.openRouterEffort {
                body["reasoning"] = ["effort": orEffort]
            }
        } else if let reasoningEffort = effort.openAIReasoningEffort {
            body["reasoning_effort"] = reasoningEffort
        }
    }

    private static func applyAnthropicThinkingEffort(
        _ effort: PhotoAIThinkingEffort,
        baseURL: String,
        to body: inout [String: Any]
    ) {
        guard effort != .default else { return }
        let isMiniMax = baseURL.lowercased().contains("minimax")

        if effort == .off {
            if isMiniMax {
                // MiniMax-M4 does not allow disabling thinking completely; fall back to lowest effort.
                body["output_config"] = ["effort": "low"]
            } else {
                body["thinking"] = ["type": "disabled"]
            }
            return
        }

        if isMiniMax {
            body["output_config"] = ["effort": effort.rawValue]
        } else {
            let claudeEffort: String = (effort == .xhigh) ? "high" : effort.rawValue
            body["output_config"] = ["effort": claudeEffort]
        }
    }

    private func resolveAnthropicEndpoint(baseURL: String) throws -> URL {
        let cleaned = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let fullString: String
        if cleaned.hasSuffix("/messages") {
            fullString = cleaned
        } else if cleaned.hasSuffix("/v1") {
            fullString = cleaned + "/messages"
        } else {
            fullString = cleaned + "/v1/messages"
        }
        guard let url = URL(string: fullString), url.scheme != nil, url.host != nil else {
            throw PhotoVisionLLMError.invalidBaseURL(baseURL)
        }
        return url
    }

    private func resolveEndpoint(baseURL: String, suffix: String) throws -> URL {
        let cleaned = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let fullString: String
        if cleaned.hasSuffix(suffix) {
            fullString = cleaned
        } else {
            fullString = cleaned + suffix
        }
        guard let url = URL(string: fullString), url.scheme != nil, url.host != nil else {
            throw PhotoVisionLLMError.invalidBaseURL(baseURL)
        }
        return url
    }

    // MARK: - Response Parsing

    private func validateHTTPResponse(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            let snippet = bodyText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240)
            throw PhotoVisionLLMError.httpError(statusCode: http.statusCode, message: String(snippet))
        }
    }

    public func extractAssistantText(from data: Data, apiProtocol: VisionAPIProtocol) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PhotoVisionLLMError.invalidResponseFormat("响应不是有效的 JSON 对象")
        }

        // Surface provider-level error envelopes returned with HTTP 200 (e.g. MiniMax base_resp or Anthropic error)
        if let errObj = root["error"] as? [String: Any],
           let errMsg = errObj["message"] as? String, !errMsg.isEmpty {
            throw PhotoVisionLLMError.invalidResponseFormat("服务端返回错误：\(errMsg)")
        }
        if let baseResp = root["base_resp"] as? [String: Any],
           let code = baseResp["status_code"] as? Int, code != 0 {
            let msg = (baseResp["status_msg"] as? String) ?? "错误码 \(code)"
            throw PhotoVisionLLMError.invalidResponseFormat("服务端返回错误（\(code)）：\(msg)")
        }

        switch apiProtocol {
        case .openAICompatible:
            if let choices = root["choices"] as? [[String: Any]],
               let first = choices.first,
               let message = first["message"] as? [String: Any] {
                if let text = message["content"] as? String,
                   !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return text
                }
                if let parts = message["content"] as? [[String: Any]] {
                    let joined = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
                    if !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return joined }
                }
                if let reasoning = message["reasoning_content"] as? String,
                   !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw PhotoVisionLLMError.invalidResponseFormat("模型仅返回了思考过程（reasoning_content），未生成最终正文结果")
                }
            }
            throw PhotoVisionLLMError.invalidResponseFormat("缺少 choices[0].message.content 字段")

        case .anthropic:
            if let content = root["content"] as? [[String: Any]] {
                let text = content.compactMap { block -> String? in
                    let blockType = block["type"] as? String
                    guard blockType == "text" || blockType == nil else { return nil }
                    return block["text"] as? String
                }.joined(separator: "\n")
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return text
                }

                let blockTypes = content.compactMap { $0["type"] as? String }
                if blockTypes.contains("thinking") {
                    let stopReason = (root["stop_reason"] as? String) ?? ""
                    if stopReason == "max_tokens" {
                        throw PhotoVisionLLMError.invalidResponseFormat("模型思考过程已耗尽输出上限（stop_reason: max_tokens），未生成最终正文结果")
                    }
                    throw PhotoVisionLLMError.invalidResponseFormat("模型仅返回了思考块（\(blockTypes.joined(separator: ", "))），未输出 text 正文")
                }
            }
            throw PhotoVisionLLMError.invalidResponseFormat("缺少 content[].text 字段")

        case .gemini:
            if let candidates = root["candidates"] as? [[String: Any]],
               let first = candidates.first,
               let content = first["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                let text = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
                if !text.isEmpty { return text }
            }
            throw PhotoVisionLLMError.invalidResponseFormat("缺少 candidates[0].content.parts[].text 字段")

        case .ollamaNative:
            if let message = root["message"] as? [String: Any],
               let text = message["content"] as? String {
                return text
            }
            if let responseText = root["response"] as? String {
                return responseText
            }
            throw PhotoVisionLLMError.invalidResponseFormat("缺少 message.content 字段")
        }
    }

    public func extractTokenUsage(from data: Data, apiProtocol: VisionAPIProtocol) -> PhotoTokenUsage? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        switch apiProtocol {
        case .openAICompatible:
            if let usage = root["usage"] as? [String: Any] {
                let prompt = (usage["prompt_tokens"] as? Int) ?? (usage["input_tokens"] as? Int) ?? 0
                let completion = (usage["completion_tokens"] as? Int) ?? (usage["output_tokens"] as? Int) ?? 0
                let total = (usage["total_tokens"] as? Int) ?? (prompt + completion)
                if total > 0 || prompt > 0 || completion > 0 {
                    return PhotoTokenUsage(promptTokens: prompt, completionTokens: completion, totalTokens: total)
                }
            }
            return nil

        case .anthropic:
            if let usage = root["usage"] as? [String: Any] {
                let input = (usage["input_tokens"] as? Int) ?? 0
                let output = (usage["output_tokens"] as? Int) ?? 0
                if input > 0 || output > 0 {
                    return PhotoTokenUsage(promptTokens: input, completionTokens: output, totalTokens: input + output)
                }
            }
            return nil

        case .gemini:
            if let meta = root["usageMetadata"] as? [String: Any] {
                let prompt = (meta["promptTokenCount"] as? Int) ?? 0
                let completion = (meta["candidatesTokenCount"] as? Int) ?? 0
                let total = (meta["totalTokenCount"] as? Int) ?? (prompt + completion)
                if total > 0 || prompt > 0 || completion > 0 {
                    return PhotoTokenUsage(promptTokens: prompt, completionTokens: completion, totalTokens: total)
                }
            }
            return nil

        case .ollamaNative:
            let prompt = (root["prompt_eval_count"] as? Int) ?? 0
            let completion = (root["eval_count"] as? Int) ?? 0
            if prompt > 0 || completion > 0 {
                return PhotoTokenUsage(promptTokens: prompt, completionTokens: completion, totalTokens: prompt + completion)
            }
            return nil
        }
    }

    public func parseEvaluationJSON(
        rawText: String,
        payloads: [PhotoImagePayload],
        modelUsed: String,
        tokenUsage: PhotoTokenUsage? = nil
    ) throws -> PhotoGroupAIResult {
        let jsonString = Self.extractJSONObjectString(from: rawText)
        guard let data = jsonString.data(using: .utf8),
              let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PhotoVisionLLMError.invalidResponseFormat("模型输出未包含可解析的 JSON：\(rawText.prefix(120))")
        }

        let byIndex = Dictionary(uniqueKeysWithValues: payloads.map { ($0.index, $0.photoID) })

        let rawBestIndex: Int?
        if let num = dict["best_index"] as? Int {
            rawBestIndex = num
        } else if let str = dict["best_index"] as? String, let parsed = Int(str.trimmingCharacters(in: .whitespaces)) {
            rawBestIndex = parsed
        } else if let dbl = dict["best_index"] as? Double {
            rawBestIndex = Int(dbl.rounded())
        } else {
            rawBestIndex = nil
        }

        var evaluations: [String: PhotoEvaluationItem] = [:]
        if let rawScores = dict["scores"] as? [[String: Any]] {
            for item in rawScores {
                let idx: Int?
                if let i = item["index"] as? Int {
                    idx = i
                } else if let s = item["index"] as? String {
                    idx = Int(s)
                } else if let d = item["index"] as? Double {
                    idx = Int(d.rounded())
                } else {
                    idx = nil
                }
                guard let idx, let photoID = byIndex[idx] else { continue }

                let score: Double
                if let d = item["score"] as? Double {
                    score = d
                } else if let i = item["score"] as? Int {
                    score = Double(i)
                } else if let s = item["score"] as? String, let d = Double(s) {
                    score = d
                } else {
                    score = 70
                }

                let note = (item["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let issues = (item["issues"] as? [String])?
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty } ?? []

                evaluations[photoID] = PhotoEvaluationItem(
                    photoID: photoID,
                    score: score,
                    note: note,
                    issues: issues
                )
            }
        }

        let bestPhotoID: String
        if let idx = rawBestIndex, let mapped = byIndex[idx] {
            bestPhotoID = mapped
        } else if let topEval = evaluations.values.max(by: { $0.score < $1.score }) {
            bestPhotoID = topEval.photoID
        } else {
            bestPhotoID = payloads[0].photoID
        }

        let reason = (dict["reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? "AI 综合表情自然度、对焦清晰度与构图推荐此张。"

        return PhotoGroupAIResult(
            bestPhotoID: bestPhotoID,
            summaryReason: reason,
            evaluations: evaluations,
            modelUsed: modelUsed,
            analyzedAt: Date(),
            tokenUsage: tokenUsage
        )
    }

    public static func extractJSONObjectString(from raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            if let firstNewline = cleaned.firstIndex(of: "\n") {
                cleaned = String(cleaned[cleaned.index(after: firstNewline)...])
            }
            if cleaned.hasSuffix("```") {
                cleaned = String(cleaned.dropLast(3))
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard let start = cleaned.firstIndex(of: "{"),
              let end = cleaned.lastIndex(of: "}") else {
            return cleaned
        }
        return String(cleaned[start...end])
    }
}
