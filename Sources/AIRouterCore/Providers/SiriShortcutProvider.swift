import Foundation

/// Siri는 외부 앱이 질문을 직접 보내고 답을 받는 공개 API가 없다.
/// 대신 "단축어(Shortcuts)" 앱의 URL 스킴으로 사용자가 만든 단축어를 실행하고(알람·타이머·전화·문자 등 기기 동작),
/// x-callback-url로 이 앱에 돌아온다. 단축어가 결과를 출력하면 `result` 파라미터로 전달된다.
///
/// 사전 준비: 단축어 앱에서 `shortcutName`(기본 "AIforMe Siri") 단축어를 만들고
/// "단축어 입력 받기 → (Siri에게 요청 처리/동작 실행) → 결과 출력" 형태로 구성.
public struct SiriShortcutProvider: AIProvider {
    public let id: ProviderID = .siri
    private let shortcutName: String
    private let callbackScheme: String
    private let openURL: @Sendable (URL) async -> Bool

    public init(shortcutName: String = "AIforMe Siri",
                callbackScheme: String = "aiforme",
                openURL: @escaping @Sendable (URL) async -> Bool) {
        self.shortcutName = shortcutName
        self.callbackScheme = callbackScheme
        self.openURL = openURL
    }

    public var isAvailable: Bool { !shortcutName.isEmpty }

    public static func makeURL(shortcutName: String, callbackScheme: String, text: String) -> URL? {
        var c = URLComponents(string: "shortcuts://x-callback-url/run-shortcut")
        c?.queryItems = [
            URLQueryItem(name: "name", value: shortcutName),
            URLQueryItem(name: "input", value: "text"),
            URLQueryItem(name: "text", value: text),
            URLQueryItem(name: "x-success", value: "\(callbackScheme)://siri-done"),
            URLQueryItem(name: "x-cancel", value: "\(callbackScheme)://siri-cancel"),
            URLQueryItem(name: "x-error", value: "\(callbackScheme)://siri-error")
        ]
        return c?.url
    }

    public func send(_ prompt: String) async throws -> AIResponse {
        guard let url = Self.makeURL(shortcutName: shortcutName, callbackScheme: callbackScheme, text: prompt),
              await openURL(url) else { throw AIError.handoffFailed }
        return AIResponse(provider: id, text: "Siri 단축어 «\(shortcutName)»로 전달했습니다. 완료되면 이 앱으로 돌아옵니다.", handedOff: true)
    }
}
