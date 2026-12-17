import SwiftUI
import AIRouterCore

struct ContentView: View {
    @StateObject private var vm = ChatViewModel()
    @State private var input = ""
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(vm.messages) { m in bubble(m) }
                        if vm.isLoading { ProgressView().padding() }
                    }
                    .padding()
                }
                Divider()
                HStack {
                    TextField("무엇이든 시키세요", text: $input, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                    Button {
                        let t = input; input = ""
                        Task { await vm.send(t) }
                    } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || vm.isLoading)
                }
                .padding()
            }
            .navigationTitle("AIforMe")
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .onOpenURL { vm.handle(url: $0) }
        }
    }

    @ViewBuilder private func bubble(_ m: ChatMessage) -> some View {
        VStack(alignment: m.role == .user ? .trailing : .leading, spacing: 4) {
            if let p = m.provider { Text(p.displayName).font(.caption.bold()).foregroundStyle(.secondary) }
            Text(m.text)
                .padding(10)
                .background(m.role == .user ? Color.accentColor.opacity(0.2)
                            : m.role == .error ? Color.red.opacity(0.15) : Color.gray.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .textSelection(.enabled)
            if let n = m.note { Text(n).font(.caption2).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: m.role == .user ? .trailing : .leading)
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var f: [String: String] = [:]

    private func field(_ title: String, _ key: String, secure: Bool = false, placeholder: String = "") -> some View {
        let binding = Binding(get: { f[key] ?? "" }, set: { f[key] = $0 })
        return Group {
            if secure { SecureField(title, text: binding) }
            else { TextField(placeholder.isEmpty ? title : placeholder, text: binding)
                .textInputAutocapitalization(.never).autocorrectionDisabled() }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("모두의 AI (앱 열기 방식)") {
                    field("A.ll (SKT) 링크", "skt.link", placeholder: "앱 URL 스킴 또는 링크")
                    field("톡톡박사 (카카오) 링크", "kakao.link", placeholder: "앱 URL 스킴 또는 링크")
                    field("이음큐브 (KT) 링크", "kt.link", placeholder: "앱 URL 스킴 또는 링크")
                    Text("공개 API가 없어, 명령을 복사하고 해당 앱/웹을 엽니다. 링크를 비워 두면 그 서비스는 제외됩니다.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Muse (앱 열기 방식)") {
                    field("Muse 링크", "muse.link", placeholder: "앱 URL 스킴 또는 링크")
                    Text("Muse 개발자 플랫폼은 커넥터 등록용이라 모델 호출 API가 없습니다. 명령을 복사하고 Muse를 엽니다.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Claude") {
                    field("Model", "claude.model", placeholder: "claude-sonnet-5-5")
                    field("API Key", "claude.key", secure: true)
                }
                Section("Siri (단축어)") {
                    field("단축어 이름", "siri.shortcut", placeholder: "AIforMe Siri")
                    Text("단축어 앱에서 같은 이름의 단축어를 만들어 두세요. 알람·타이머·전화 같은 기기 동작 명령이 여기로 전달됩니다.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("설정")
            .toolbar { Button("저장") { save(); dismiss() } }
            .onAppear(load)
        }
    }

    private static let plain = ["skt.link", "kakao.link", "kt.link", "muse.link", "claude.model", "siri.shortcut"]
    private static let secret = ["claude.key"]

    private func load() {
        Self.plain.forEach { f[$0] = Settings.string($0) }
        Self.secret.forEach { f[$0] = Keychain.get($0) }
    }
    private func save() {
        Self.plain.forEach { Settings.defaults.set(f[$0] ?? "", forKey: $0) }
        Self.secret.forEach { Keychain.set(f[$0] ?? "", for: $0) }
    }
}
