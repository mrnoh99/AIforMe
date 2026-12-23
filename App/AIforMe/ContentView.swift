import SwiftUI
import UIKit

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
                        if vm.isLoading {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(vm.currentProvider.map { "\($0.displayName)에 묻는 중…" } ?? "분류 중…")
                                    .font(.caption).foregroundStyle(.secondary)
                                Button("취소") { vm.cancel() }.font(.caption)
                            }
                            .padding()
                        }
                    }
                    .padding()
                }
                Divider()
                HStack {
                    // 한 줄 입력: Return(Enter) 키가 곧 전송이다.
                    TextField("무엇이든 시키세요", text: $input)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.send)
                        .onSubmit(submit)
                    Button(action: submit) {
                        Image(systemName: "arrow.up.circle.fill").font(.title)
                    }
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

    private func submit() {
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !vm.isLoading else { return }
        input = ""
        Task { await vm.send(t) }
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
            if m.canReread {
                HStack(spacing: 16) {
                    Button("답이 덜 보이면 다시 읽기") { Task { await vm.reread(m) } }
                    if let d = m.diagnostics {
                        Button("진단 복사") { UIPasteboard.general.string = d }
                    }
                }
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: m.role == .user ? .trailing : .leading)
    }
}

struct WebTarget: Identifiable {
    let id: ProviderID
    let url: URL
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var f: [String: String] = [:]
    @State private var webTarget: WebTarget?

    private func field(_ title: String, _ key: String, secure: Bool = false, placeholder: String = "") -> some View {
        let binding = Binding(get: { f[key] ?? "" }, set: { f[key] = $0 })
        return Group {
            if secure { SecureField(title, text: binding) }
            else { TextField(placeholder.isEmpty ? title : placeholder, text: binding)
                .textInputAutocapitalization(.never).autocorrectionDisabled() }
        }
    }

    private func webURL(_ key: String) -> URL? {
        guard let u = URL(string: (f["\(key).link"] ?? "").trimmingCharacters(in: .whitespaces)),
              ["http", "https"].contains(u.scheme?.lowercased()) else { return nil }
        return u
    }

    private func serviceSection(_ id: ProviderID, _ key: String) -> some View {
        Section(id.displayName) {
            field("링크", "\(key).link", placeholder: "https://… (웹 주소)")
            if let url = webURL(key) {
                Button("열어서 로그인/확인") { webTarget = WebTarget(id: id, url: url) }
            }
            DisclosureGroup("고급: CSS 선택자 (선택)") {
                field("입력창", "\(key).sel.input", placeholder: "입력창 CSS 선택자")
                field("전송 버튼", "\(key).sel.send", placeholder: "전송 버튼 CSS 선택자")
                field("답변 영역", "\(key).sel.answer", placeholder: "답변 영역 CSS 선택자")
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("서비스 링크에 웹 주소(https)를 넣으면 앱 안의 웹 화면에서 질문하고 답을 읽어 옵니다. 처음 한 번 '열어서 로그인'으로 로그인하세요. 웹 주소가 아닌 앱 URL 스킴을 넣으면 명령을 복사하고 앱만 엽니다. 링크를 비우면 그 서비스는 제외됩니다.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(Settings.webServices, id: \.1) { serviceSection($0.0, $0.1) }
                Section("진단") {
                    Button("마지막 웹 읽기 진단 복사") {
                        UIPasteboard.general.string = WebBroker.shared.latestDiagnostics ?? "아직 웹 읽기 기록이 없습니다."
                    }
                    Text("웹 답변이 이상하게 읽히면 복사해서 보내 주세요. 읽은 줄, 걸러낸 줄, 완료 판정 이유가 들어 있습니다.")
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
            .onAppear(perform: load)
            .sheet(item: $webTarget) { WebWindowView(id: $0.id, url: $0.url) }
        }
    }

    private static let plain: [String] = Settings.webServices.flatMap { k in
        ["\(k.1).link", "\(k.1).sel.input", "\(k.1).sel.send", "\(k.1).sel.answer"]
    } + ["claude.model", "siri.shortcut"]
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
