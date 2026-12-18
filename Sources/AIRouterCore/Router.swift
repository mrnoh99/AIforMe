import Foundation

/// 1단계: 키워드 규칙으로 빠르게 분류. 아무 규칙에도 안 걸리면 confidence 0.
public struct RuleClassifier: Sendable {
    public init() {}

    static let keywords: [Capability: [String]] = [
        .deviceAction: ["알람", "타이머", "전화", "문자 보내", "메시지 보내", "볼륨", "밝기", "와이파이", "블루투스",
                        "손전등", "음악 틀", "재생해", "일정 추가", "미리 알림", "리마인더",
                        "set an alarm", "set a timer", "call ", "turn on", "turn off", "remind me"],
        .coding: ["코드", "함수", "버그", "에러", "컴파일", "스위프트", "파이썬", "자바스크립트", "정규식", "api", "sql",
                  "swift", "python", "javascript", "typescript", "bug", "compile", "refactor", "```"],
        .reasoning: ["증명", "계산", "수학", "논리", "분석", "비교해", "장단점", "왜 그런", "추론", "확률",
                     "prove", "calculate", "analyze", "compare", "why does"],
        .writing: ["써줘", "작성해", "요약", "번역", "이메일", "메일 써", "자기소개서", "보고서", "다듬어", "교정",
                   "summarize", "translate", "rewrite", "draft", "proofread"],
        .koreanCulture: ["한국", "서울", "부산", "맛집", "사자성어", "속담", "한글", "명절", "추석", "설날", "한복",
                         "수능", "공공기관", "행정", "민원", "세금", "연말정산"],
        .realtimeInfo: ["날씨", "뉴스", "주가", "환율", "오늘", "내일", "지금", "최신", "실시간", "경기 결과",
                        "weather", "news", "stock", "latest", "today"],
        .imageUnderstanding: ["이미지", "사진", "그림", "스크린샷", "image", "photo", "screenshot"]
    ]

    public func classify(_ prompt: String) -> (capability: Capability, confidence: Double) {
        let text = prompt.lowercased()
        var best: (Capability, Int) = (.generalChat, 0)
        var total = 0
        for (cap, words) in Self.keywords {
            let hits = words.filter { text.contains($0) }.count
            total += hits
            // 동점이면 열거 순서가 아니라 deviceAction 우선(안전하게 기기 동작을 먼저 잡는다)
            if hits > best.1 || (hits == best.1 && hits > 0 && cap == .deviceAction) { best = (cap, hits) }
        }
        guard best.1 > 0 else { return (.generalChat, 0) }
        return (best.0, Double(best.1) / Double(max(total, 1)))
    }
}

public struct Router: Sendable {
    public var providers: [ProviderID: any AIProvider]
    public var table: RoutingTable
    /// 규칙으로 분류가 안 될 때 분류를 맡길 AI의 우선순위
    public var classifierPreference: [ProviderID]
    public var confidenceThreshold: Double

    public init(providers: [any AIProvider],
                table: RoutingTable = .default,
                classifierPreference: [ProviderID] = [.claude],
                confidenceThreshold: Double = 0.6) {
        self.providers = Dictionary(uniqueKeysWithValues: providers.map { ($0.id, $0) })
        self.table = table
        self.classifierPreference = classifierPreference
        self.confidenceThreshold = confidenceThreshold
    }

    /// 분류 → 후보 순위 결정. 네트워크는 규칙이 애매할 때만 쓴다.
    public func decide(_ prompt: String, excluding: Set<ProviderID> = []) async -> RoutingDecision {
        var (cap, conf) = RuleClassifier().classify(prompt)
        var how = "규칙"
        if conf < confidenceThreshold, let llmCap = await classifyWithLLM(prompt, excluding: excluding) {
            cap = llmCap
            how = "LLM 분류"
        }
        let usable = providers.values.filter { $0.isAvailable && !excluding.contains($0.id) }
        func sorted(by c: Capability, _ list: [any AIProvider]) -> [ProviderID] {
            list.sorted {
                let a = table.score($0.id, c), b = table.score($1.id, c)
                if a != b { return a > b }
                return ProviderID.allCases.firstIndex(of: $0.id)! < ProviderID.allCases.firstIndex(of: $1.id)!
            }.map(\.id)
        }
        var ranking = sorted(by: cap, usable.filter { table.score($0.id, cap) > 0 })
        var reason = "\(how)로 '\(cap.rawValue)'로 분류"
        // 그 분야에 맞는 AI가 설정되어 있지 않으면, 일반 대화가 가능한 다른 AI로 대체한다.
        // (기기 동작은 Siri 전용이라 대체하지 않는다.)
        if ranking.isEmpty && cap != .deviceAction {
            ranking = sorted(by: .generalChat, usable.filter { table.score($0.id, .generalChat) > 0 })
            if !ranking.isEmpty { reason += " · 해당 분야 AI가 없어 일반 대화 AI로 대체" }
        }
        return RoutingDecision(capability: cap, ranking: ranking, reason: reason)
    }

    public func run(_ prompt: String, excluding: Set<ProviderID> = []) async throws -> RouteResult {
        let decision = await decide(prompt, excluding: excluding)
        guard !decision.ranking.isEmpty else { throw AIError.noCandidate }
        var attempts: [Attempt] = []
        for id in decision.ranking {
            guard let p = providers[id] else { continue }
            do {
                let r = try await p.send(prompt)
                attempts.append(Attempt(provider: id, error: nil))
                return RouteResult(response: r, decision: decision, attempts: attempts)
            } catch {
                attempts.append(Attempt(provider: id, error: error.localizedDescription))
            }
        }
        throw AIError.allFailed(attempts)
    }

    private func classifyWithLLM(_ prompt: String, excluding: Set<ProviderID>) async -> Capability? {
        let names = Capability.allCases.map(\.rawValue).joined(separator: ", ")
        let q = "다음 사용자 명령을 아래 분류 중 정확히 하나로만 답하세요(단어 하나만 출력).\n분류: \(names)\n명령: \(prompt)"
        for id in classifierPreference where !excluding.contains(id) {
            guard let p = providers[id], p.isAvailable,
                  let out = try? await p.send(q).text.lowercased() else { continue }
            if let cap = Capability.allCases.first(where: { out.contains($0.rawValue.lowercased()) }) { return cap }
        }
        return nil
    }
}
