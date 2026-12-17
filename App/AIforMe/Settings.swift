import Foundation
import Security
import UIKit
import AIRouterCore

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

    static func string(_ key: String, default d: String = "") -> String {
        defaults.string(forKey: key) ?? d
    }

    /// 설정에서 라우터를 만든다. 앱 화면과 Siri(App Intent)가 같은 경로를 쓴다.
    static func makeRouter() -> Router {
        let providers: [any AIProvider] = [
            OpenAICompatibleProvider(id: .modu,
                                     baseURL: URL(string: string("modu.baseURL")),
                                     apiKey: Keychain.get("modu.key"),
                                     model: string("modu.model")),
            OpenAICompatibleProvider(id: .muse,
                                     baseURL: URL(string: string("muse.baseURL")),
                                     apiKey: Keychain.get("muse.key"),
                                     model: string("muse.model")),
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
