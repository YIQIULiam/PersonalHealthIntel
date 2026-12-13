import Foundation

struct ImagePayload: Sendable {
    let mimeType: String
    let base64Data: String
}

enum LlmError: LocalizedError {
    case missingApiKey
    case invalidUrl(String)
    case httpError(Int, String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .missingApiKey:
            return "尚未配置大模型 API Key，请前往“档案 -> AI与隐私”填写。"
        case .invalidUrl(let url):
            return "无效的 API 地址: \(url)"
        case .httpError(let code, let detail):
            return "模型接口请求失败 (HTTP \(code)): \(detail.prefix(220))"
        case .emptyResponse:
            return "模型未返回有效文本内容"
        }
    }
}

/// 统一多模态与流式大模型客户端（兼容 OpenAI 协议与 Google Gemini 原生协议）
actor LlmClient {
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 120
        cfg.timeoutIntervalForResource = 180
        self.session = URLSession(configuration: cfg)
    }

    func testConnection(config: AiPrivacyConfig) async throws -> String {
        guard config.isConfigured else { throw LlmError.missingApiKey }
        return try await complete(
            config: config,
            systemPrompt: "你是连通性测试接口。",
            userPrompt: "请仅回复“连接正常”四个字，不要输出其他任何字符。",
            images: [],
            jsonMode: false
        )
    }

    func complete(
        config: AiPrivacyConfig,
        systemPrompt: String,
        userPrompt: String,
        images: [ImagePayload] = [],
        jsonMode: Bool = false
    ) async throws -> String {
        guard config.isConfigured else { throw LlmError.missingApiKey }
        let model = images.isEmpty ? config.textModel : config.visionModel
        switch config.llmProtocol {
        case .openAICompat:
            return try await callOpenAICompatible(
                config: config,
                model: model,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                images: images,
                jsonMode: jsonMode
            )
        case .geminiNative:
            return try await callGeminiNative(
                config: config,
                model: model,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                images: images,
                jsonMode: jsonMode
            )
        }
    }

    func streamChat(
        config: AiPrivacyConfig,
        systemPrompt: String,
        history: [(role: String, content: String)],
        onDelta: @Sendable (String) async -> Void
    ) async throws -> String {
        guard config.isConfigured else { throw LlmError.missingApiKey }
        switch config.llmProtocol {
        case .openAICompat:
            return try await streamOpenAICompatible(
                config: config,
                systemPrompt: systemPrompt,
                history: history,
                onDelta: onDelta
            )
        case .geminiNative:
            let merged = history.map { item in
                let prefix = item.role == "USER" ? "用户：" : "健康助手："
                return "\(prefix)\(item.content)"
            }.joined(separator: "\n")
            let full = try await callGeminiNative(
                config: config,
                model: config.textModel,
                systemPrompt: systemPrompt,
                userPrompt: merged,
                images: [],
                jsonMode: false
            )
            await onDelta(full)
            return full
        }
    }

    // MARK: - OpenAI Compatible Implementation

    private func callOpenAICompatible(
        config: AiPrivacyConfig,
        model: String,
        systemPrompt: String,
        userPrompt: String,
        images: [ImagePayload],
        jsonMode: Bool
    ) async throws -> String {
        let base = config.baseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let urlString = base.hasSuffix("/chat/completions") ? base : "\(base)/chat/completions"
        guard let url = URL(string: urlString), url.scheme?.lowercased() == "https", url.host != nil else {
            throw LlmError.invalidUrl("请填写 HTTPS 服务地址")
        }

        let userContent: Any
        if images.isEmpty {
            userContent = userPrompt
        } else {
            var parts: [[String: Any]] = [["type": "text", "text": userPrompt]]
            for img in images {
                parts.append([
                    "type": "image_url",
                    "image_url": ["url": "data:\(img.mimeType);base64,\(img.base64Data)"]
                ])
            }
            userContent = parts
        }

        var body: [String: Any] = [
            "model": model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userContent]
            ]
        ]
        if jsonMode {
            body["response_format"] = ["type": "json_object"]
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(statusCode) {
            if jsonMode && statusCode == 400 {
                return try await callOpenAICompatible(
                    config: config,
                    model: model,
                    systemPrompt: systemPrompt,
                    userPrompt: userPrompt,
                    images: images,
                    jsonMode: false
                )
            }
            let errText = String(data: data, encoding: .utf8) ?? ""
            throw LlmError.httpError(statusCode, errText)
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LlmError.emptyResponse
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func streamOpenAICompatible(
        config: AiPrivacyConfig,
        systemPrompt: String,
        history: [(role: String, content: String)],
        onDelta: @Sendable (String) async -> Void
    ) async throws -> String {
        let base = config.baseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let urlString = base.hasSuffix("/chat/completions") ? base : "\(base)/chat/completions"
        guard let url = URL(string: urlString), url.scheme?.lowercased() == "https", url.host != nil else {
            throw LlmError.invalidUrl("请填写 HTTPS 服务地址")
        }

        var messages: [[String: Any]] = [["role": "system", "content": systemPrompt]]
        for msg in history {
            messages.append([
                "role": msg.role == "USER" ? "user" : "assistant",
                "content": msg.content
            ])
        }

        let body: [String: Any] = [
            "model": config.textModel,
            "temperature": 0.3,
            "stream": true,
            "messages": messages
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await session.bytes(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(statusCode) else {
            throw LlmError.httpError(statusCode, "流式对话请求被拒绝")
        }

        var accumulated = ""
        for try await line in bytes.lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("data:") else { continue }
            let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" || payload.isEmpty { continue }
            if let jsonData = payload.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
               let choices = obj["choices"] as? [[String: Any]],
               let delta = choices.first?["delta"] as? [String: Any],
               let token = delta["content"] as? String,
               !token.isEmpty {
                accumulated += token
                await onDelta(token)
            }
        }
        return accumulated
    }

    // MARK: - Google Gemini Native Implementation

    private func callGeminiNative(
        config: AiPrivacyConfig,
        model: String,
        systemPrompt: String,
        userPrompt: String,
        images: [ImagePayload],
        jsonMode: Bool
    ) async throws -> String {
        let base = config.baseUrl.isEmpty ? "https://generativelanguage.googleapis.com" : config.baseUrl
        let cleanModel = model.replacingOccurrences(of: "models/", with: "")
        let urlString = "\(base)/v1beta/models/\(cleanModel):generateContent"
        guard let url = URL(string: urlString), url.scheme?.lowercased() == "https", url.host != nil else {
            throw LlmError.invalidUrl("请填写 HTTPS 服务地址")
        }

        var parts: [[String: Any]] = [["text": userPrompt]]
        for img in images {
            parts.append([
                "inlineData": [
                    "mimeType": img.mimeType,
                    "data": img.base64Data
                ]
            ])
        }

        var genConfig: [String: Any] = ["temperature": 0.2]
        if jsonMode {
            genConfig["responseMimeType"] = "application/json"
        }

        let body: [String: Any] = [
            "systemInstruction": [
                "parts": [["text": systemPrompt]]
            ],
            "contents": [
                ["role": "user", "parts": parts]
            ],
            "generationConfig": genConfig
        ]

        var request = URLRequest(url: url)
        request.setValue(config.apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(statusCode) {
            let errText = String(data: data, encoding: .utf8) ?? ""
            throw LlmError.httpError(statusCode, errText)
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let respParts = content["parts"] as? [[String: Any]] else {
            throw LlmError.emptyResponse
        }
        let combined = respParts.compactMap { $0["text"] as? String }.joined()
        guard !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LlmError.emptyResponse
        }
        return combined.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
