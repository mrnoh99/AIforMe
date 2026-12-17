import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// `/chat/completions` 형식(OpenAI 호환)을 쓰는 AI용 범용 어댑터.
/// 모두의 AI, Muse의 공식 API 사양이 확정되면 baseURL/model/헤더만 맞추거나,
/// 형식이 다르면 이 파일을 참고해 전용 Provider를 하나 더 만들면 된다.
public struct OpenAICompatibleProvider: AIProvider {
    public let id: ProviderID
    private let baseURL: URL?
    private let apiKey: String
    private let model: String
    private let session: URLSession

    public init(id: ProviderID, baseURL: URL?, apiKey: String, model: String,
                session: URLSession = .shared) {
        self.id = id
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.session = session
    }

    public var isAvailable: Bool { baseURL != nil && !apiKey.isEmpty && !model.isEmpty }

    public func send(_ prompt: String) async throws -> AIResponse {
        guard isAvailable, let baseURL else { throw AIError.notConfigured(id) }
        let json = try await HTTP.postJSON(
            url: baseURL.appendingPathComponent("chat/completions"),
            headers: ["Authorization": "Bearer \(apiKey)"],
            body: ["model": model, "messages": [["role": "user", "content": prompt]]],
            session: session)
        guard let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String else { throw AIError.badResponse }
        return AIResponse(provider: id, text: text)
    }
}
