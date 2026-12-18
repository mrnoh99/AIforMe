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

    func send(_ prompt: String) async {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        messages.append(.init(role: .user, text: text))
        isLoading = true
        defer { isLoading = false }
        do {
            let r = try await Settings.makeRouter().run(text)
            let failed = r.attempts.filter { $0.error != nil }.map { $0.provider.displayName }
            var note = r.decision.reason
            if !failed.isEmpty { note += " · 폴백: \(failed.joined(separator: ", ")) 실패" }
            let p = r.response.provider
            messages.append(.init(role: .ai, text: r.response.text, provider: p, note: note,
                                  prompt: text, canReread: Settings.webSelectors(for: p) != nil,
                                  diagnostics: WebBroker.shared.diagnostics(for: p)))
        } catch {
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
            messages.append(.init(role: .ai, text: result ?? "완료되었습니다.", provider: .siri))
        case "siri-cancel":
            messages.append(.init(role: .error, text: "Siri 단축어가 취소되었습니다."))
        case "siri-error":
            messages.append(.init(role: .error, text: "Siri 단축어 실행 중 오류가 발생했습니다."))
        default: break
        }
    }
}
