import Foundation
import Security
import UIKit

/// 키는 Keychain, 나머지(엔드포인트/모델/단축어 이름)는 UserDefaults.
enum Keychain {
    static func set(_ value: String, for key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        guard !value.isEmpty else { return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: key,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

enum Settings {
    static let defaults = UserDefaults.standard
    static let webServices: [(ProviderID, String)] = [(.skt, "skt"), (.kakao, "kakao"), (.kt, "kt"), (.muse, "muse")]

    /// 웹 연동(https 링크)이 설정된 서비스의 선택자. 없으면 nil.
    static func webSelectors(for id: ProviderID) -> WebSelectors? {
        guard let key = webServices.first(where: { $0.0 == id })?.1,
              let u = URL(string: string("\(key).link").trimmingCharacters(in: .whitespaces)),
              ["http", "https"].contains(u.scheme?.lowercased()) else { return nil }
        return WebSelectors(input: string("\(key).sel.input"), send: string("\(key).sel.send"),
                            answer: string("\(key).sel.answer"))
    }

    static func string(_ key: String, default d: String = "") -> String {
        defaults.string(forKey: key) ?? d
    }

    /// 설정에서 라우터를 만든다. 앱 화면과 Siri(App Intent)가 같은 경로를 쓴다.
    static func makeRouter() -> Router {
        let openApp: @Sendable (URL) async -> Bool = { url in
            await MainActor.run { UIApplication.shared.open(url); return true }
        }
        let copy: @Sendable (String) async -> Void = { text in
            await MainActor.run { UIPasteboard.general.string = text }
        }
        // 웹 주소(https)면 앱 안 웹뷰로 질문하고 답을 가져오고, 그 밖의 링크(앱 URL 스킴)면 복사 후 앱만 연다.
        let moduApps: [any AIProvider] = webServices.map { (id, key) in
            let link = URL(string: string("\(key).link").trimmingCharacters(in: .whitespaces))
            if let link, ["http", "https"].contains(link.scheme?.lowercased()) {
                return WebChatProvider(id: id, url: link,
                                       selectors: WebSelectors(input: string("\(key).sel.input"),
                                                               send: string("\(key).sel.send"),
                                                               answer: string("\(key).sel.answer")))
            }
            return AppLinkProvider(id: id, link: link, copyToClipboard: copy, openURL: openApp)
        }
        let providers: [any AIProvider] = moduApps + [
            ClaudeProvider(apiKey: Keychain.get("claude.key"),
                           model: string("claude.model", default: "claude-sonnet-5-5")),
            SiriShortcutProvider(shortcutName: string("siri.shortcut", default: "AIforMe Siri"),
                                 openURL: { url in
                                     await MainActor.run {
                                         UIApplication.shared.open(url)
                                         return true
                                     }
                                 })
        ]
        return Router(providers: providers)
    }
}
