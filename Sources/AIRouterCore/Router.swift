import Foundation

/// 1단계: 키워드 규칙으로 빠르게 분류. 아무 규칙에도 안 걸리면 confidence 0.
public struct RuleClassifier: Sendable {
    public init() {}

    static let keywords: [Capability: [String]] = [
        .deviceAction: ["알람", "타이머", "전화", "문자 보내", "메시지 보내", "볼륨", "밝기", "와이파이", "블루투스",
                        "손전등", "음악 틀", "재생해", "일정 추가", "미리 알림", "리마인더",
                        "set an alarm", "set a timer", "call", "turn on", "turn off", "remind me"],
        .coding: ["코드", "함수", "버그", "에러", "컴파일", "스위프트", "파이썬", "자바스크립트", "정규식", "api", "sql",
                  "swift", "python", "javascript", "typescript", "bug", "compile", "refactor", "```"],
        .reasoning: ["증명", "계산", "수학", "논리", "분석", "비교해", "장단점", "왜 그런", "추론", "확률",
                     "prove", "calculate", "analyze", "compare", "why does"],
        .writing: ["써줘", "작성해", "요약", "번역", "이메일", "메일 써", "자기소개서", "보고서", "다듬어", "교정",
                   "summarize", "translate", "rewrite", "draft", "proofread"],
        .koreanCulture: ["한국", "서울", "부산", "맛집", "사자성어", "속담", "한글", "명절", "추석", "설날", "한복",
                         "수능", "공공기관", "행정", "민원", "세금", "연말정산"],
        // '오늘/내일/지금' 같은 흔한 시간 단어만으로는 실시간 정보로 보지 않는다(오탐이 많다).
        .realtimeInfo: ["날씨", "뉴스", "주가", "환율", "시세", "속보", "미세먼지", "교통상황", "현재 시각", "몇 시",
                        "최신", "실시간", "경기 결과", "경기 일정", "weather", "news", "stock", "latest"],
        .imageUnderstanding: ["이미지", "사진", "그림", "스크린샷", "image", "photo", "screenshot"]
    ]

    public func classify(_ prompt: String) -> (capability: Capability, confidence: Double) {
        let text = prompt.lowercased()
        // 영문 키워드는 단어 단위로 비교한다('api'가 'capital' 안에서 걸리지 않도록).
        let tokens = text.split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) }).map(String.init)
        func matches(_ word: String) -> Bool {
            let isPlainASCIIWord = word.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
            guard isPlainASCIIWord else { return text.contains(word) }   // 한글/구/기호는 부분 일치
            // 4글자 이상이면 어미 변화(compile→compiler)를 허용하고, 짧은 단어는 정확히 일치해야 한다.
            return tokens.contains { word.count >= 4 ? $0.hasPrefix(word) : $0 == word }
        }
        var best: (Capability, Int) = (.generalChat, 0)
        var total = 0
        for (cap, words) in Self.keywords {
            let hits = words.filter(matches).count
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
    /// `deprioritized`: 최근 실패한 AI. 후보에서 빼지는 않고 같은 조건이면 뒤로 보낸다.
    public func decide(_ prompt: String, excluding: Set<ProviderID> = [],
                       deprioritized: Set<ProviderID> = []) async -> RoutingDecision {
        var (cap, conf) = RuleClassifier().classify(prompt)
        var how = "규칙"
        if conf < confidenceThreshold, let llmCap = await classifyWithLLM(prompt, excluding: excluding) {
            cap = llmCap
            how = "LLM 분류"
        }
        let usable = providers.values.filter { $0.isAvailable && !excluding.contains($0.id) }
        func sorted(by c: Capability, _ list: [any AIProvider]) -> [ProviderID] {
            list.sorted {
                let da = deprioritized.contains($0.id), db = deprioritized.contains($1.id)
                if da != db { return !da }                       // 최근 실패한 AI는 뒤로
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

    /// `onAttempt`: AI에 보내기 직전에 불린다(진행 상황 표시용).
    public func run(_ prompt: String, excluding: Set<ProviderID> = [],
                    deprioritized: Set<ProviderID> = [],
                    onAttempt: (@Sendable (ProviderID) -> Void)? = nil) async throws -> RouteResult {
        let decision = await decide(prompt, excluding: excluding, deprioritized: deprioritized)
        guard !decision.ranking.isEmpty else { throw AIError.noCandidate }
        var attempts: [Attempt] = []
        for id in decision.ranking {
            try Task.checkCancellation()                          // 취소되면 다음 AI로 넘어가지 않는다
            guard let p = providers[id] else { continue }
            onAttempt?(id)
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
