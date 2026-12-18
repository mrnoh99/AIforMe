import Foundation

/// 통합 대상 AI. 새 AI를 붙이려면 case 추가 + AIProvider 구현 + RoutingTable 항목만 추가하면 된다.
public enum ProviderID: String, Codable, CaseIterable, Sendable, Hashable {
    case skt     // 모두의 AI · SKT A.ll
    case kakao   // 모두의 AI · 카카오 톡톡박사
    case kt      // 모두의 AI · KT 이음큐브
    case muse    // Muse
    case claude  // Claude
    case siri    // Siri (단축어 핸드오프)

    public var displayName: String {
        switch self {
        case .skt: return "A.ll (SKT)"
        case .kakao: return "톡톡박사 (카카오)"
        case .kt: return "이음큐브 (KT)"
        case .muse: return "Muse"
        case .claude: return "Claude"
        case .siri: return "Siri"
        }
    }
}

/// 명령의 성격. 라우터가 입력을 이 중 하나로 분류한다.
public enum Capability: String, Codable, CaseIterable, Sendable, Hashable {
    case deviceAction      // 알람/타이머/전화/문자/기기 설정 → Siri
    case coding            // 코드 작성·디버깅
    case reasoning         // 수학·논리·분석·비교
    case writing           // 글쓰기·요약·번역·이메일
    case koreanCulture     // 한국 문화/지역/생활 정보
    case realtimeInfo      // 날씨·뉴스·시세 등 최신 정보
    case imageUnderstanding
    case generalChat
}

public struct AIResponse: Sendable {
    public let provider: ProviderID
    public let text: String
    /// true면 답이 이 앱 안에서 생성된 게 아니라 다른 앱(Siri/단축어)에 넘겨진 것.
    public let handedOff: Bool

    public init(provider: ProviderID, text: String, handedOff: Bool = false) {
        self.provider = provider
        self.text = text
        self.handedOff = handedOff
    }
}

public struct RoutingDecision: Sendable {
    public let capability: Capability
    /// 시도 순서(1순위부터). 앞이 실패하면 다음으로 폴백.
    public let ranking: [ProviderID]
    public let reason: String
}

public struct Attempt: Sendable {
    public let provider: ProviderID
    public let error: String?   // nil이면 성공
}

public struct RouteResult: Sendable {
    public let response: AIResponse
    public let decision: RoutingDecision
    public let attempts: [Attempt]
}

public enum AIError: Error, LocalizedError, Sendable {
    case notConfigured(ProviderID)
    case http(status: Int, body: String)
    case badResponse
    case handoffFailed
    case noCandidate
    case web(String)
    case allFailed([Attempt])

    public var errorDescription: String? {
        switch self {
        case .notConfigured(let p): return "\(p.displayName): API 키/엔드포인트가 설정되지 않았습니다."
        case .http(let s, let b): return "HTTP \(s): \(b.prefix(200))"
        case .web(let m): return m
        case .badResponse: return "응답을 해석할 수 없습니다."
        case .handoffFailed: return "단축어를 실행하지 못했습니다. 단축어 이름을 확인하세요."
        case .noCandidate: return "이 명령을 처리할 수 있는 AI가 없습니다. 설정(⚙︎)에서 Claude API 키나 서비스 앱 링크를 입력하세요. (알람·타이머 등 기기 동작은 Siri 단축어 설정이 필요합니다.)"
        case .allFailed(let a):
            return "모든 AI가 실패했습니다: " + a.map { "\($0.provider.displayName)(\($0.error ?? "-"))" }.joined(separator: ", ")
        }
    }
}
