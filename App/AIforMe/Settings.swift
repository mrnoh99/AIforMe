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
        // 이 기기에서만, 잠금 해제 후에만 읽을 수 있게 한다(백업/이전 대상 제외).
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess { NSLog("Keychain 저장 실패: \(status)") }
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
        guard let key = webServices.first(where: { $0.0 == id })?.1, webURL(key) != nil else { return nil }
        return selectors(key)
    }

    /// 설정된 링크가 http(s)이면 그 URL, 아니면 nil.
    private static func webURL(_ key: String) -> URL? {
        guard let u = URL(string: string("\(key).link").trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(u.scheme?.lowercased()) else { return nil }
        return u
    }

    private static func selectors(_ key: String) -> WebSelectors {
        WebSelectors(input: string("\(key).sel.input"), send: string("\(key).sel.send"),
                     answer: string("\(key).sel.answer"))
    }

    /// 최근 실패한 서비스(앱 실행 중 기억). 같은 조건이면 뒤로 보낸다.
    @MainActor static var recentFailures: Set<ProviderID> = []

    static func string(_ key: String, default d: String = "") -> String {
        defaults.string(forKey: key) ?? d
    }

    /// 설정에서 라우터를 만든다. 앱 화면과 Siri(App Intent)가 같은 경로를 쓴다.
    /// `backgroundOnly`: Siri(App Intent)처럼 화면이 없는 경로. 웹뷰/앱 전환이 필요한 서비스는 뺀다.
    static func makeRouter(backgroundOnly: Bool = false) -> Router {
        let openApp: @Sendable (URL) async -> Bool = { url in
            await MainActor.run { UIApplication.shared.open(url); return true }
        }
        let copy: @Sendable (String) async -> Void = { text in
            await MainActor.run { UIPasteboard.general.string = text }
        }
        // 웹 주소(https)면 앱 안 웹뷰로 질문하고 답을 가져오고, 그 밖의 링크(앱 URL 스킴)면 복사 후 앱만 연다.
        let moduApps: [any AIProvider] = backgroundOnly ? [] : webServices.map { (id, key) in
            if let link = webURL(key) {
                return WebChatProvider(id: id, url: link, selectors: selectors(key))
            }
            return AppLinkProvider(id: id, link: URL(string: string("\(key).link").trimmingCharacters(in: .whitespacesAndNewlines)),
                                   copyToClipboard: copy, openURL: openApp)
        }
        var providers: [any AIProvider] = moduApps + [
            ClaudeProvider(apiKey: Keychain.get("claude.key"),
                           model: string("claude.model", default: "claude-sonnet-5-5"))
        ]
        if !backgroundOnly {
            providers.append(SiriShortcutProvider(shortcutName: string("siri.shortcut", default: "AIforMe Siri"),
                                                  openURL: openApp))
        }
        return Router(providers: providers)
    }
}
