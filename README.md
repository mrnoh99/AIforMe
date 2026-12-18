# AIforMe

명령을 입력하면 가장 적합한 AI(모두의 AI 3사 · Muse · Claude · Siri). 현재 답을 앱 안으로 가져오는 AI는 Claude뿐이고 나머지는 앱 열기/Siri 핸드오프를 골라 보내고 답을 가져오는 iOS 앱.

## 동작
1. **분류** – 키워드 규칙으로 명령 성격(기기 동작/코딩/추론/글쓰기/한국 문화/실시간 정보/…)을 판정. 애매하면 LLM에게 분류를 맡김.
2. **순위** – `RoutingTable`(AI별 분야 점수)로 후보 순위 결정. 키가 없는 AI는 자동 제외.
3. **실행 + 폴백** – 1순위가 실패하면 다음 후보로 자동 재시도. 앱 화면에 라우팅 근거와 폴백 기록 표시.

## Mac에서 빌드 (Xcode 15+)
```
git clone https://github.com/mrnoh99/AIforMe.git
cd AIforMe
open AIforMe.xcodeproj
```
0. 개인용이라 무료 Apple ID로 본인 기기에 설치할 수 있다(7일마다 재서명 필요).
1. 왼쪽 프로젝트 → **AIforMe** 타깃 → *Signing & Capabilities*에서 **Team**을 본인 계정으로 선택 (시뮬레이터만 쓰면 생략 가능). 필요하면 Bundle Identifier(`com.example.AIforMe`)를 바꾼다.
2. 시뮬레이터나 기기를 고르고 ▶︎ Run. iOS 16.4 이상.
3. 앱 우상단 ⚙︎ 설정에서 Claude API 키와 각 서비스의 앱 링크를 입력.

별도 도구 설치나 패키지 설정이 필요 없다. 코어 소스(`Sources/AIRouterCore`)가 앱 타깃에 직접 들어 있다.

## 구조
- `Sources/AIRouterCore` – UI 무관 코어(라우터, 어댑터). SwiftPM 패키지이기도 해서 `swift test`로 단위 테스트 가능
- `App/AIforMe` – SwiftUI 앱, 설정 화면, Siri용 App Intent, `Info.plist`
- `AIforMe.xcodeproj` – `scripts/generate_xcodeproj.rb`로 생성(파일을 추가/삭제하면 `gem install xcodeproj && ruby scripts/generate_xcodeproj.rb`로 재생성, 또는 Xcode에서 직접 추가)
- `server/` – Muse 커넥터용 MCP 서버(아래)

## Siri 통합 (양방향)
- **Siri → 앱**: "AIforMe에게 물어봐" (App Intent). 라우터가 AI를 골라 답을 Siri가 말해 줌.
- **앱 → Siri**: Siri는 외부에서 질문을 보내고 답을 받는 API가 없으므로, 단축어 앱의 `AIforMe Siri` 단축어를 x-callback-url로 실행하는 방식. 알람·타이머·전화 등 기기 동작 명령이 여기로 감. 단축어는 사용자가 한 번 만들어야 함.

## 확인되지 않은 가정 (중요)
- **모두의 AI**(ai4all.go.kr)는 단일 AI가 아니라 SKT A.ll · 카카오 톡톡박사 · KT 이음큐브를 모은 포털이며 공개 개발자 API가 확인되지 않았다. 그래서 3사를 각각 `AppLinkProvider`로 두고, 명령을 클립보드에 복사한 뒤 설정에 입력한 앱 링크를 여는 방식이다. 답은 앱으로 돌아오지 않는다. 각 앱의 URL 스킴은 확인하지 못해 설정에서 직접 입력한다.
- **Muse**(platform.muse.ai)의 개발자 플랫폼은 외부 API/MCP 서버를 Muse에 붙이는 *커넥터* 등록용이다(문서 `/docs` 확인). Muse를 모델처럼 호출하는 API는 문서에 없어, 모두의 AI와 같은 앱 열기 방식(`AppLinkProvider`)으로 연결했다. `OpenAICompatibleProvider`는 앞으로 OpenAI 호환 AI를 붙일 때 쓴다.
- `RoutingTable.default`의 점수는 임의의 초기값. 사용하며 조정.
- 이 코드는 Swift 툴체인이 없는 Linux 환경에서 작성되어 **컴파일·테스트·실기기 실행을 하지 않았다.** Xcode 프로젝트 파일도 Linux에서 스크립트로 생성했으므로 첫 빌드에서 컴파일 오류나 설정 문제가 나올 수 있다. 오류 메시지를 알려주면 고친다.
- 개인용 앱이므로 API 키는 설정 화면에서 입력해 기기 Keychain에 저장한다(서버 프록시 불필요). App Store 배포나 타인 공유 시에는 이 방식을 바꿔야 한다.

## Muse 커넥터용 MCP 서버 (`server/`)
Muse 개발자 플랫폼은 외부 API/MCP 서버를 Muse에 붙이는 방식이라, 라우팅 기능을 Muse가 쓰도록 MCP 서버를 따로 만들었다. iOS 앱과 별개로 외부에서 접근 가능한 곳에 배포해야 한다.

- 도구: `classify_command`(분류+AI 순위, 읽기 전용), `ask_best_ai`(Claude가 1순위면 답까지 가져오고, 아니면 추천만 반환)
- 실행: `cd server && npm install && MCP_BEARER_TOKEN=<임의의 긴 값> ANTHROPIC_API_KEY=<키> npm start` → `POST /mcp` (Streamable HTTP)
- `MCP_BEARER_TOKEN`이 없으면 서버가 시작하지 않고, 틀린 토큰은 401. 테스트: `npm test`
- 로컬 smoke test(initialize 없이 stateless 호출, 인증, 도구 목록/호출)는 통과했다.
- **제출은 하지 않았다.** platform.muse.ai의 Submit a connector에는 HTTPS 엔드포인트, 인증 정보, 도구 문서, 개인정보 처리방침이 필요하고 심사가 있다. 가이드라인은 "Muse가 시작한 작업을 끝까지 완료"하고 "브라우저보다 나은 가치"를 요구하는데, 이 서버는 분류/추천 위주라 **심사를 통과하지 못할 수 있다.**
- 분류 규칙과 점수표가 `Router.swift`와 `server/router.mjs`에 중복되어 있어 함께 수정해야 한다.
