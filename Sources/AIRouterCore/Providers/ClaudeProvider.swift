import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Anthropic Messages API.
public struct ClaudeProvider: AIProvider {
    public let id: ProviderID = .claude
    private let apiKey: String
    private let model: String
    private let session: URLSession

    public init(apiKey: String, model: String = "claude-sonnet-5-5", session: URLSession = .shared) {
        self.apiKey = apiKey
        self.model = model
        self.session = session
    }

    public var isAvailable: Bool { !apiKey.isEmpty }

    public func send(_ prompt: String) async throws -> AIResponse {
        guard isAvailable else { throw AIError.notConfigured(id) }
        let json = try await HTTP.postJSON(
            url: URL(string: "https://api.anthropic.com/v1/messages")!,
            headers: ["x-api-key": apiKey, "anthropic-version": "2023-06-01"],
            body: ["model": model, "max_tokens": 2048,
                   "messages": [["role": "user", "content": prompt]]],
            session: session)
        guard let blocks = json["content"] as? [[String: Any]] else { throw AIError.badResponse }
        let text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
        guard !text.isEmpty else { throw AIError.badResponse }
        return AIResponse(provider: id, text: text)
    }
}
