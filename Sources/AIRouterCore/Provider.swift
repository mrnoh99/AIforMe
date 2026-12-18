import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol AIProvider: Sendable {
    var id: ProviderID { get }
    /// 키/엔드포인트가 설정되어 실제로 호출 가능한 상태인지.
    var isAvailable: Bool { get }
    func send(_ prompt: String) async throws -> AIResponse
}

/// AI별 "누가 무엇을 잘하는가" 점수표(0~10). 0 또는 항목 없음 = 그 분야엔 후보로 쓰지 않음.
/// 아래 기본값은 가정이다. 실제 사용하며 Settings/코드에서 조정할 것.
public struct RoutingTable: Sendable {
    public var strengths: [ProviderID: [Capability: Int]]

    public init(strengths: [ProviderID: [Capability: Int]]) {
        self.strengths = strengths
    }

    public static let `default` = RoutingTable(strengths: [
        .siri: [.deviceAction: 10],
        // 모두의 AI 3사: 앱 핸드오프라 답을 앱으로 가져오지 못한다. 한국 생활·행정 분야에만 후보로 둔다.
        .skt: [.koreanCulture: 8, .realtimeInfo: 5, .generalChat: 4],
        .kakao: [.koreanCulture: 8, .realtimeInfo: 5, .generalChat: 4],
        .kt: [.koreanCulture: 8, .realtimeInfo: 5, .generalChat: 4],
        // Muse: 모델 호출 API가 없어 앱 핸드오프. 답을 못 가져오므로 낮게 두고 Claude 폴백/실시간 정보용으로만 쓴다.
        .muse: [.realtimeInfo: 6, .imageUnderstanding: 5, .generalChat: 3, .writing: 3, .reasoning: 3, .coding: 3],
        .claude: [.coding: 10, .reasoning: 9, .writing: 9, .generalChat: 8, .imageUnderstanding: 7, .koreanCulture: 6]
    ])

    public func score(_ p: ProviderID, _ c: Capability) -> Int { strengths[p]?[c] ?? 0 }
}

/// 공통 HTTP 헬퍼
enum HTTP {
    static func postJSON(url: URL, headers: [String: String], body: [String: Any],
                         session: URLSession) async throws -> [String: Any] {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw AIError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw AIError.http(status: http.statusCode, body: String(data: data, encoding: .utf8) ?? "")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AIError.badResponse }
        return json
    }
}
