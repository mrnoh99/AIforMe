import Foundation

/// 공개 API가 없는 AI(모두의 AI 3사 서비스 등)용 어댑터.
/// 명령을 클립보드에 복사하고 해당 앱(URL 스킴/유니버설 링크)을 연다. 답은 앱 안으로 가져오지 못한다.
/// 실제 링크는 사용자가 설정에 입력한다(앱별 URL 스킴은 확인되지 않아 코드에 넣지 않았다).
public struct AppLinkProvider: AIProvider {
    public let id: ProviderID
    private let link: URL?
    private let copyToClipboard: @Sendable (String) async -> Void
    private let openURL: @Sendable (URL) async -> Bool

    public init(id: ProviderID, link: URL?,
                copyToClipboard: @escaping @Sendable (String) async -> Void,
                openURL: @escaping @Sendable (URL) async -> Bool) {
        self.id = id
        self.link = link
        self.copyToClipboard = copyToClipboard
        self.openURL = openURL
    }

    public var isAvailable: Bool { link != nil }

    public func send(_ prompt: String) async throws -> AIResponse {
        guard let link else { throw AIError.notConfigured(id) }
        await copyToClipboard(prompt)
        guard await openURL(link) else { throw AIError.handoffFailed }
        return AIResponse(provider: id,
                          text: "명령을 복사하고 \(id.displayName)을(를) 열었습니다. 앱에서 붙여넣어 질문하세요.",
                          handedOff: true)
    }
}
