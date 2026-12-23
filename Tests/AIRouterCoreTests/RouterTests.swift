import XCTest
@testable import AIRouterCore

private struct Mock: AIProvider {
    let id: ProviderID
    var isAvailable = true
    var fail = false
    var reply = "ok"
    func send(_ prompt: String) async throws -> AIResponse {
        if fail { throw AIError.badResponse }
        return AIResponse(provider: id, text: reply)
    }
}

final class RouterTests: XCTestCase {
    func testRuleClassification() {
        let c = RuleClassifier()
        XCTAssertEqual(c.classify("내일 아침 7시 알람 맞춰줘").capability, .deviceAction)
        XCTAssertEqual(c.classify("이 Swift 코드 버그 찾아줘").capability, .coding)
        XCTAssertEqual(c.classify("추석 명절 인사말 써줘").capability == .koreanCulture
                       || c.classify("추석 명절 인사말 써줘").capability == .writing, true)
        XCTAssertEqual(c.classify("안녕").confidence, 0)
    }

    func testDeviceActionGoesToSiri() async throws {
        let r = Router(providers: [Mock(id: .siri), Mock(id: .claude), Mock(id: .muse), Mock(id: .kt)])
        let res = try await r.run("10분 타이머 설정해줘")
        XCTAssertEqual(res.response.provider, .siri)
    }

    func testCodingPrefersClaude() async throws {
        let r = Router(providers: [Mock(id: .claude), Mock(id: .muse), Mock(id: .kt)])
        let res = try await r.run("파이썬 함수 버그 고쳐줘")
        XCTAssertEqual(res.response.provider, .claude)
    }

    func testFallbackOnFailure() async throws {
        let r = Router(providers: [Mock(id: .claude, fail: true), Mock(id: .muse), Mock(id: .kt)])
        let res = try await r.run("파이썬 함수 버그 고쳐줘")
        XCTAssertNotEqual(res.response.provider, .claude)
        XCTAssertEqual(res.attempts.first?.provider, .claude)
        XCTAssertNotNil(res.attempts.first?.error)
    }

    func testUnavailableProviderSkipped() async {
        let r = Router(providers: [Mock(id: .claude, isAvailable: false)])
        do { _ = try await r.run("파이썬 코드"); XCTFail() } catch { }
    }

    func testAmbiguousUsesLLMClassifier() async throws {
        let r = Router(providers: [Mock(id: .claude, reply: "coding"), Mock(id: .muse)])
        let d = await r.decide("이거 좀 봐줘")
        XCTAssertEqual(d.capability, .coding)
    }

    func testFallsBackToGeneralChatWhenNoSpecialist() async throws {
        // 실시간 정보 담당(Muse)이 없어도, 설정된 일반 대화 AI(.kt)로 대체된다.
        let r = Router(providers: [Mock(id: .kt)])
        let res = try await r.run("오늘의날씨는?")
        XCTAssertEqual(res.response.provider, .kt)
    }

    func testNoFallbackForDeviceAction() async {
        let r = Router(providers: [Mock(id: .claude)])
        do { _ = try await r.run("알람 맞춰줘"); XCTFail() } catch { }
    }

    func testASCIIKeywordsMatchWholeWords() {
        let c = RuleClassifier()
        XCTAssertEqual(c.classify("capital of France").confidence, 0)          // 'api'가 capital 안에서 걸리면 안 된다
        XCTAssertEqual(c.classify("Please compile this").capability, .coding)  // 어미 변화는 허용
        XCTAssertEqual(c.classify("call mom").capability, .deviceAction)
        XCTAssertEqual(c.classify("recall the plot").confidence, 0)
    }

    func testCommonTimeWordsAreNotRealtime() {
        let c = RuleClassifier()
        XCTAssertEqual(c.classify("오늘 기분이 어때").confidence, 0)
        XCTAssertEqual(c.classify("지금 뭐 하고 있어").confidence, 0)
        XCTAssertEqual(c.classify("오늘 수원 날씨 알려줘").capability, .realtimeInfo)
    }

    func testDeprioritizedProviderGoesLast() async {
        let r = Router(providers: [Mock(id: .skt), Mock(id: .kakao), Mock(id: .kt)])
        let normal = await r.decide("추석 명절 인사")
        XCTAssertEqual(normal.ranking.first, .skt)
        let demoted = await r.decide("추석 명절 인사", deprioritized: [.skt])
        XCTAssertEqual(demoted.ranking.last, .skt)
        XCTAssertEqual(demoted.ranking.first, .kakao)
    }

    func testOnAttemptReportsEachTry() async throws {
        final class Box: @unchecked Sendable { var ids: [ProviderID] = [] }
        let box = Box()
        let r = Router(providers: [Mock(id: .claude, fail: true), Mock(id: .muse)])
        _ = try await r.run("파이썬 함수 버그 고쳐줘") { box.ids.append($0) }
        XCTAssertEqual(box.ids, [.claude, .muse])
    }

    func testCancelledRunStopsBeforeNextProvider() async {
        let r = Router(providers: [Mock(id: .claude, fail: true), Mock(id: .muse)])
        let t = Task { try await r.run("파이썬 함수 버그 고쳐줘") }
        t.cancel()
        do { _ = try await t.value; XCTFail("취소되어야 한다") } catch { /* CancellationError 등 */ }
    }

    func testSiriURL() {
        let u = SiriShortcutProvider.makeURL(shortcutName: "AIforMe Siri", callbackScheme: "aiforme", text: "알람 7시")
        XCTAssertTrue(u?.absoluteString.hasPrefix("shortcuts://x-callback-url/run-shortcut?") ?? false)
    }
}
