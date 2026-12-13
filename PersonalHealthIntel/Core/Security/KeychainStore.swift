import Foundation
import Security

enum LlmProtocol: String, CaseIterable, Codable, Sendable {
    case openAICompat = "OPENAI_COMPAT"
    case geminiNative = "GEMINI_NATIVE"

    var label: String {
        switch self {
        case .openAICompat:
            return "OpenAI 兼容协议 (GPT-4o / 通义千问VL / DeepSeek / SiliconFlow)"
        case .geminiNative:
            return "Google Gemini 原生协议 (Gemini 2.5 Flash / Pro)"
        }
    }
}

struct AiPrivacyConfig: Codable, Equatable, Sendable {
    var llmProtocol: LlmProtocol = .openAICompat
    var baseUrl: String = "https://api.openai.com/v1"
    var apiKey: String = ""
    var visionModel: String = "gpt-4o"
    var textModel: String = "gpt-4o"
    var enablePrivacyRedaction: Bool = true

    var isConfigured: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// 基于 iOS 系统 Keychain (仅限本机解锁读取 ThisDeviceOnly) 的安全配置存储
enum KeychainStore {
    private static let service = "com.health.personalintel.keychain"
    private static let account = "ai_privacy_config_v1"

    static func loadConfig() -> AiPrivacyConfig {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let decoded = try? JSONDecoder().decode(AiPrivacyConfig.self, from: data) else {
            return AiPrivacyConfig()
        }
        return decoded
    }

    @discardableResult
    static func saveConfig(_ config: AiPrivacyConfig) -> Bool {
        var normalized = config
        normalized.baseUrl = config.baseUrl
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        normalized.apiKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.visionModel = config.visionModel.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.textModel = config.textModel.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let data = try? JSONEncoder().encode(normalized) else { return false }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let values = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }
}
