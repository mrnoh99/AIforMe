import Foundation
import AIRouterCore

struct ChatMessage: Identifiable {
    let id = UUID()
    enum Role { case user, ai, error }
    let role: Role
    let text: String
    var provider: ProviderID?
    var note: String?   // 라우팅 근거/폴백 기록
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
            messages.append(.init(role: .ai, text: r.response.text, provider: r.response.provider, note: note))
        } catch {
            messages.append(.init(role: .error, text: error.localizedDescription))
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
