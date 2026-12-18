import SwiftUI
import WebKit

/// 서비스별 CSS 선택자 override(선택). 비워 두면 페이지에서 입력창/전송 버튼/답변을 자동 탐지한다.
struct WebSelectors: Sendable {
    var input = ""
    var send = ""
    var answer = ""
}

/// 공개 API가 없는 AI 웹 서비스를 앱 안의 WKWebView로 조작한다.
/// 페이지를 열고 → 입력창에 질문을 넣고 → 전송하고 → 답이 안정될 때까지 기다린 뒤 텍스트를 읽어 온다.
/// 사이트 구조는 확인하지 못했으므로 자동 탐지는 휴리스틱이다. 안 맞으면 설정의 CSS 선택자로 보정한다.
@MainActor
final class WebBroker: NSObject, WKNavigationDelegate {
    static let shared = WebBroker()

    private var views: [ProviderID: WKWebView] = [:]
    private var waiters: [ObjectIdentifier: (gen: Int, cont: CheckedContinuation<Void, Error>)] = [:]
    private var generation = 0

    /// 서비스별 웹뷰(쿠키/로그인은 기기에 영구 저장).
    func webView(for id: ProviderID) -> WKWebView {
        if let v = views[id] { return v }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let v = WKWebView(frame: UIScreen.main.bounds, configuration: cfg)
        v.navigationDelegate = self
        views[id] = v
        return v
    }

    private var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
    }

    /// 화면 뒤쪽(앱 UI 아래)에 붙여 둔다. 숨김(isHidden)이면 JS가 멈출 수 있어 가려진 채로 둔다.
    @discardableResult
    func attachHidden(_ id: ProviderID) -> Bool {
        let v = webView(for: id)
        guard let window = keyWindow else { return false }
        v.isUserInteractionEnabled = false
        v.frame = window.bounds
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.insertSubview(v, at: 0)
        return true
    }

    func ask(_ id: ProviderID, url: URL, prompt: String, selectors: WebSelectors) async throws -> String {
        guard attachHidden(id) else { throw AIError.web("앱 화면이 활성 상태가 아닙니다. 앱을 열어 둔 채로 다시 시도하세요.") }
        let v = webView(for: id)
        try await load(v, url)
        return try await run(v, mode: "ask", prompt: prompt, selectors: selectors)
    }

    /// 이미 열려 있는 서비스 화면에서 답을 다시 읽는다(질문은 다시 보내지 않는다).
    func reread(_ id: ProviderID, prompt: String, selectors: WebSelectors) async throws -> String {
        guard attachHidden(id) else { throw AIError.web("앱 화면이 활성 상태가 아닙니다.") }
        return try await run(webView(for: id), mode: "read", prompt: prompt, selectors: selectors)
    }

    private func run(_ v: WKWebView, mode: String, prompt: String, selectors: WebSelectors) async throws -> String {
        let result = try await v.callAsyncJavaScript(
            Self.script,
            arguments: ["mode": mode, "prompt": prompt, "selInput": selectors.input,
                        "selSend": selectors.send, "selAnswer": selectors.answer],
            in: nil, contentWorld: .page)
        guard let dict = result as? [String: Any] else { throw AIError.badResponse }
        if let err = dict["error"] as? String { throw AIError.web(err) }
        guard let answer = dict["answer"] as? String, !answer.isEmpty else {
            throw AIError.web("답변을 읽지 못했습니다.")
        }
        return answer
    }

    // MARK: 페이지 로딩

    private func load(_ v: WKWebView, _ url: URL) async throws {
        generation += 1
        let gen = generation
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            waiters[ObjectIdentifier(v)] = (gen, c)
            v.load(URLRequest(url: url))
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                self?.finish(v, gen: gen, error: AIError.web("페이지 로딩 시간 초과"))
            }
        }
    }

    private func finish(_ v: WKWebView, gen: Int?, error: Error?) {
        let key = ObjectIdentifier(v)
        guard let w = waiters[key], gen == nil || w.gen == gen else { return }
        waiters[key] = nil
        if let error { w.cont.resume(throwing: error) } else { w.cont.resume() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(webView, gen: nil, error: nil)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(webView, gen: nil, error: AIError.web("페이지 로딩 실패: \(error.localizedDescription)"))
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(webView, gen: nil, error: AIError.web("페이지 로딩 실패: \(error.localizedDescription)"))
    }

    // MARK: 페이지 안에서 실행되는 스크립트

    private static let script = #"""
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    const visible = e => {
      const r = e.getBoundingClientRect(), s = getComputedStyle(e);
      return r.width > 0 && r.height > 0 && s.visibility !== 'hidden' && s.display !== 'none';
    };
    const q = s => { try { return s ? document.querySelector(s) : null; } catch (e) { return null; } };
    async function waitFor(fn, ms) {
      const t = Date.now();
      while (Date.now() - t < ms) { const v = fn(); if (v) return v; await sleep(300); }
      return null;
    }
    function findInput() {
      const c = [...document.querySelectorAll(
        'textarea,[contenteditable]:not([contenteditable="false"]),input[type="text"],input[type="search"],input:not([type])')]
        .filter(e => visible(e) && !e.disabled && !e.readOnly);
      c.sort((a, b) => b.getBoundingClientRect().bottom - a.getBoundingClientRect().bottom);
      return c[0] || null;
    }
    function setText(el, text) {
      el.focus();
      if (el.isContentEditable) {
        const sel = window.getSelection(), range = document.createRange();
        range.selectNodeContents(el); sel.removeAllRanges(); sel.addRange(range);
        document.execCommand('insertText', false, text);
        if (!(el.innerText || '').includes(text.slice(0, 5))) {
          el.textContent = text;
          el.dispatchEvent(new InputEvent('input', {bubbles: true, data: text, inputType: 'insertText'}));
        }
      } else {
        const proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
        Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, text);
        el.dispatchEvent(new Event('input', {bubbles: true}));
        el.dispatchEvent(new Event('change', {bubbles: true}));
      }
    }
    function findSend(input) {
      const ok = b => visible(b) && !b.disabled && b.getAttribute('aria-disabled') !== 'true';
      let root = input.closest('form') || input.parentElement;
      for (let i = 0; i < 6 && root; i++) {
        const bs = [...root.querySelectorAll('button,[role="button"],input[type="submit"]')].filter(ok);
        const named = bs.filter(b =>
          /send|submit|전송|보내|입력|확인/i.test((b.getAttribute('aria-label') || '') + ' ' + (b.title || '') + ' ' +
            (b.innerText || '') + ' ' + (b.className && b.className.toString() || '')) || b.type === 'submit');
        if (named.length) return named[named.length - 1];
        root = root.parentElement;
      }
      return null;
    }
    function pressEnter(el) {
      for (const t of ['keydown', 'keypress', 'keyup'])
        el.dispatchEvent(new KeyboardEvent(t, {key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true}));
    }
    const lines = () => document.body.innerText.split('\n').map(s => s.trim()).filter(Boolean);
    // 페이지(대화 목록 등)가 다 뜰 때까지 기다린 뒤 기준선을 잡는다.
    async function settle() {
      let prev = -1, since = Date.now(); const t = Date.now();
      while (Date.now() - t < 8000) {
        const n = document.body.innerText.length;
        if (n !== prev) { prev = n; since = Date.now(); } else if (Date.now() - since > 1500) break;
        await sleep(300);
      }
    }

    let input = null;
    const baseline = new Map();
    if (mode === 'ask') {
      input = await waitFor(() => q(selInput) || findInput(), 20000);
      if (!input) return {error: '입력창을 찾지 못했습니다. 로그인이 필요하거나(설정 > 열어서 로그인) 입력창 CSS 선택자를 지정해야 합니다.'};
      await settle();
      for (const l of lines()) baseline.set(l, (baseline.get(l) || 0) + 1);

      setText(input, prompt);
      await sleep(500);
      const btn = q(selSend) || findSend(input);
      if (btn) btn.click(); else pressEnter(input);
    }

    const key = prompt.trim().slice(0, 30);
    // 대화창에 표시된 '내 질문' 위치를 찾는다. 사이드바/목록(nav, aside 등)은 제외한다.
    function echoIndex(all) {
      const leaves = [...document.querySelectorAll('body *')].filter(e =>
        e.children.length === 0 && (e.innerText || '').includes(key) && (!input || (!input.contains(e) && !e.contains(input))));
      if (!leaves.length) return -1;
      const main = leaves.filter(e => visible(e) &&
        !e.closest('nav,aside,[role="navigation"],[class*="sidebar" i],[class*="drawer" i],[class*="history" i]'));
      const echo = (main.length ? main : leaves).slice(-1)[0];
      const k = leaves.indexOf(echo);                 // 문서 순서상 몇 번째인지
      const idxs = [];
      all.forEach((l, i) => { if (l.includes(key)) idxs.push(i); });
      if (!idxs.length) return -1;
      return idxs[Math.min(k, idxs.length - 1)];
    }

    // 답이 아닌 화면 문구(시각, 버튼 라벨, 면책 문구, 상태 표시)
    const NOISE = [
      /^(오전|오후)\s*\d{1,2}:\d{2}$/, /^\d{1,2}:\d{2}$/, /^응답된 메시지$/, /^응답 중$/, /^응답이 도착했어요\.?$/,
      /AI가 생성한 콘텐츠/, /^(복사|공유|좋아요|싫어요|다시 생성|재생성|Copy|Share|Regenerate|Like|Dislike)$/i,
      // 출처/검색 결과 카드: '(새 창 열림)', '출처 4건 더보기', 도메인만 있는 줄, 날짜만 있는 줄
      /^\(새 창 열림\)$/, /^출처\s*\d+건(\s*더보기)?$/, /^(https?:\/\/)?[a-z0-9-]+(\.[a-z0-9-]+)+(\/\S*)?$/i,
      /^\d{4}[.\-]\d{1,2}[.\-]\d{1,2}\.?$/
    ];
    // 이 문구가 보이면 아직 답을 만드는 중이다.
    const PENDING = /응답 중|생각 중|답변을 (생성|작성)|입력 중|검색 중|분석 중|작성 중|생성 중|잠깐 쉬어가는 타임|잠시만 기다|Thinking|Generating|Searching|Typing/i;

    // 생성 중이면 화면에 '중지/Stop' 버튼이 떠 있다.
    const generating = () => [...document.querySelectorAll('button,[role="button"]')].some(b =>
      visible(b) && /중지|정지|멈추|생성 중단|^stop|stop generating|stop response/i.test(
        (b.getAttribute('aria-label') || '') + ' ' + (b.title || '') + ' ' + (b.innerText || '')));

    // 답변이 끝났다는 화면 신호(접근성 상태 문구)
    const DONE = /^응답이 도착했어요\.?$|^응답 완료$/;

    const answerNow = () => {
      if (selAnswer) {
        const els = [...document.querySelectorAll(selAnswer)];
        const last = els[els.length - 1];
        return {text: last ? last.innerText.trim() : '', pending: false, done: false};
      }
      const all = lines();
      const idx = echoIndex(all);
      const base = new Map(baseline), fresh = [];
      // 내 질문 아래쪽(= 답변 영역)만, 전송 전부터 있던 화면 문구는 제외하고 취한다.
      const src = idx >= 0 ? all.slice(idx + 1) : all;
      for (const l of src) {
        const b = base.get(l) || 0;
        if (b > 0) { base.set(l, b - 1); continue; }
        if (l === prompt.trim()) continue;
        fresh.push(l);
      }
      const pending = fresh.some(l => PENDING.test(l)) || generating();
      const done = fresh.some(l => DONE.test(l));
      const text = fresh.filter(l => !NOISE.some(re => re.test(l))).join('\n');
      return {text, pending, done};
    };

    // 다시 읽기: 질문은 보내지 않고, 지금 화면에 있는 답을 다시 읽는다.
    if (mode === 'read') {
      const a = answerNow();
      return a.text ? {answer: a.text} : {error: '화면에서 답을 찾지 못했습니다.'};
    }

    const start = Date.now();
    let last = '', lastChange = Date.now(), seen = false, pending = false, done = false;
    while (Date.now() - start < 120000) {
      await sleep(500);
      const a = answerNow();
      pending = a.pending; done = a.done;
      if (a.text !== last) { last = a.text; lastChange = Date.now(); }
      if (a.text) seen = true;
      const stable = Date.now() - lastChange, elapsed = Date.now() - start;
      // 진행 표시가 없으면 4초(짧은 글은 10초), 있어도 30초간 변화가 없으면 완료로 본다(최소 5초 경과).
      // 완료 신호가 보이면 1.5초만 더 기다린다.
      if (seen && elapsed > 2000 && done && stable > 1500) break;
      // 읽은 글이 짧으면(출처 제목만 먼저 뜨는 경우 등) 본문이 아직일 수 있어 더 오래 기다린다.
      const idle = last.length < 300 ? 20000 : 4000;
      if (seen && elapsed > 5000 && ((stable > idle && !pending) || stable > 30000)) break;
    }
    if (!last) return {error: '답변을 읽지 못했습니다. 답변 영역 CSS 선택자를 지정해 보세요.'};
    return {answer: last};
    """#
}

/// 로그인/동작 확인용으로 서비스 웹 화면을 직접 보여 준다.
struct WebWindowView: View {
    let id: ProviderID
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebViewHost(id: id, url: url)
                .navigationTitle(id.displayName)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("닫기") { dismiss() } }
        }
        .onDisappear { WebBroker.shared.attachHidden(id) }
    }
}

struct WebViewHost: UIViewRepresentable {
    let id: ProviderID
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let v = WebBroker.shared.webView(for: id)
        v.isUserInteractionEnabled = true
        if v.url == nil { v.load(URLRequest(url: url)) }
        return v
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// 설정에 웹 주소(https)가 있는 서비스는 이 어댑터로 질문하고 답을 가져온다.
struct WebChatProvider: AIProvider {
    let id: ProviderID
    let url: URL
    let selectors: WebSelectors

    var isAvailable: Bool { true }

    func send(_ prompt: String) async throws -> AIResponse {
        let text = try await WebBroker.shared.ask(id, url: url, prompt: prompt, selectors: selectors)
        return AIResponse(provider: id, text: text)
    }
}
