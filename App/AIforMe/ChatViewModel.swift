import Foundation

struct ChatMessage: Identifiable {
    let id = UUID()
    enum Role { case user, ai, error }
    let role: Role
    var text: String
    var provider: ProviderID?
    var note: String?   // 라우팅 근거/폴백 기록
    var prompt: String?        // 웹 답변을 다시 읽을 때 쓴다
    var canReread = false
    var diagnostics: String?   // 웹 읽기 진단(복사용)
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var isLoading = false

    /// 지금 질문을 보내고 있는 AI(진행 표시용)
    @Published var currentProvider: ProviderID?
    private var sendTask: Task<Void, Never>?
    private var generation = 0   // 취소된 요청의 늦은 결과를 버리기 위한 번호

    /// 진행 중인 질문을 취소한다. 웹뷰 스크립트는 중간에 못 끊으므로 화면은 즉시 풀고 늦은 결과는 버린다.
    func cancel() {
        guard isLoading else { return }
        generation += 1
        sendTask?.cancel()
        sendTask = nil
        isLoading = false
        currentProvider = nil
        messages.append(.init(role: .error, text: "취소했습니다."))
    }

    func send(_ prompt: String) async {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }
        messages.append(.init(role: .user, text: text))
        isLoading = true
        generation += 1
        let mine = generation
        let task = Task { await self.run(text, generation: mine) }
        sendTask = task
        await task.value
        if generation == mine { sendTask = nil; isLoading = false; currentProvider = nil }
    }

    private func run(_ text: String, generation mine: Int) async {
        do {
            let r = try await Settings.makeRouter().run(text, deprioritized: Settings.recentFailures) { [weak self] id in
                Task { @MainActor in self?.currentProvider = id }
            }
            guard mine == generation else { return }
            Settings.recentFailures.subtract([r.response.provider])
            Settings.recentFailures.formUnion(r.attempts.filter { $0.error != nil }.map(\.provider))
            let failed = r.attempts.filter { $0.error != nil }.map { $0.provider.displayName }
            var note = r.decision.reason
            if !failed.isEmpty { note += " · 폴백: \(failed.joined(separator: ", ")) 실패" }
            let p = r.response.provider
            messages.append(.init(role: .ai, text: r.response.text, provider: p, note: note,
                                  prompt: text, canReread: Settings.webSelectors(for: p) != nil,
                                  diagnostics: WebBroker.shared.diagnostics(for: p)))
        } catch is CancellationError {
            return   // cancel()이 이미 안내했다
        } catch {
            guard mine == generation else { return }
            messages.append(.init(role: .error, text: error.localizedDescription))
        }
    }

    /// 웹 서비스 화면에 지금 보이는 답을 다시 읽어 이 메시지를 갱신한다(답이 늦게 완성된 경우).
    func reread(_ m: ChatMessage) async {
        guard let p = m.provider, let prompt = m.prompt, let sel = Settings.webSelectors(for: p),
              let i = messages.firstIndex(where: { $0.id == m.id }) else { return }
        do {
            let t = try await WebBroker.shared.reread(p, prompt: prompt, selectors: sel)
            messages[i].text = t
            messages[i].diagnostics = WebBroker.shared.diagnostics(for: p)
            messages[i].note = "화면에서 다시 읽음"
        } catch {
            messages[i].note = "다시 읽기 실패: \(error.localizedDescription)"
        }
    }

    /// 단축어 x-callback 복귀: aiforme://siri-done?result=...
    func handle(url: URL) {
        guard url.scheme == "aiforme" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch url.host {
        case "siri-done":
            let result = items.first { $0.name == "result" }?.value
            messages.append(.init(role: .ai, text: result ?? "완료되었습니다.", provider: .siri,
                                  note: "단축어 결과"))
        case "siri-cancel":
            messages.append(.init(role: .error, text: "Siri 단축어가 취소되었습니다."))
        case "siri-error":
            messages.append(.init(role: .error, text: "Siri 단축어 실행 중 오류가 발생했습니다."))
        default: break
        }
    }
}
