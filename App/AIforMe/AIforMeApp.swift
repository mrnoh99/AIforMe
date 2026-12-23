import SwiftUI
import AppIntents

@main
struct AIforMeApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

/// "Siri야, AIforMe에게 물어봐" → 라우터가 가장 적합한 AI로 분배하고 답을 Siri가 읽어 준다.
/// Siri 핸드오프는 제외(Siri → 앱 → Siri 무한 루프 방지). 화면이 필요한 웹/앱 전환 서비스도 제외(Claude API만 사용).
struct AskAIforMeIntent: AppIntent {
    static var title: LocalizedStringResource = "AIforMe에게 묻기"
    static var description = IntentDescription("명령을 가장 적합한 AI에 분배해 답을 받아옵니다.")

    @Parameter(title: "명령", requestValueDialog: "무엇을 시킬까요?")
    var prompt: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let r = try await Settings.makeRouter(backgroundOnly: true).run(prompt, excluding: [.siri])
        let answer = "\(r.response.provider.displayName): \(r.response.text)"
        return .result(value: r.response.text, dialog: IntentDialog(stringLiteral: answer))
    }
}

struct AIforMeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskAIforMeIntent(),
                    phrases: ["\(.applicationName)에게 물어봐", "Ask \(.applicationName)"],
                    shortTitle: "AIforMe에게 묻기",
                    systemImageName: "sparkles")
    }
}
