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

## Siri 통합 (양방향)
- **Siri → 앱**: "AIforMe에게 물어봐" (App Intent). 화면이 없는 경로라 웹/앱 전환 서비스는 빼고 Claude API로만 답해 Siri가 말해 줌.
- **앱 → Siri**: Siri는 외부에서 질문을 보내고 답을 받는 API가 없으므로, 단축어 앱의 `AIforMe Siri` 단축어를 x-callback-url로 실행하는 방식. 알람·타이머·전화 등 기기 동작 명령이 여기로 감. 단축어는 사용자가 한 번 만들어야 함.

## 확인되지 않은 가정 (중요)
- **모두의 AI**(ai4all.go.kr)는 단일 AI가 아니라 SKT A.ll · 카카오 톡톡박사 · KT 이음큐브를 모은 포털이며 공개 개발자 API가 확인되지 않았다. 그래서 3사를 각각 `AppLinkProvider`로 두고, 명령을 클립보드에 복사한 뒤 설정에 입력한 앱 링크를 여는 방식이다. 답은 앱으로 돌아오지 않는다. 각 앱의 URL 스킴은 확인하지 못해 설정에서 직접 입력한다.
- **Muse**(platform.muse.ai)의 개발자 플랫폼은 외부 API/MCP 서버를 Muse에 붙이는 *커넥터* 등록용이다(문서 `/docs` 확인). Muse를 모델처럼 호출하는 API는 문서에 없어, 모두의 AI와 같은 앱 열기 방식(`AppLinkProvider`)으로 연결했다. `OpenAICompatibleProvider`는 앞으로 OpenAI 호환 AI를 붙일 때 쓴다.
- `RoutingTable.default`의 점수는 임의의 초기값. 사용하며 조정.
- 이 코드는 Swift 툴체인이 없는 Linux 환경에서 작성되어 **컴파일·테스트·실기기 실행을 하지 않았다.** Xcode 프로젝트 파일도 Linux에서 스크립트로 생성했으므로 첫 빌드에서 컴파일 오류나 설정 문제가 나올 수 있다. 오류 메시지를 알려주면 고친다.
- 개인용 앱이므로 API 키는 설정 화면에서 입력해 기기 Keychain에 저장한다(서버 프록시 불필요). App Store 배포나 타인 공유 시에는 이 방식을 바꿔야 한다.

## 빌드 번호
프로젝트 파일의 Build(`CURRENT_PROJECT_VERSION`)는 **다음 커밋의 커밋 수**로 기록되어 Xcode의 General 탭 Build 칸에 보인다. 커밋할 때마다 자동으로 올리려면 clone 후 한 번 `sh scripts/install_hooks.sh`를 실행한다(pre-commit 훅). 수동으로는 `sh scripts/bump_build.sh`.

## 웹 답변 읽기: 시험과 진단
- **시험**: `tests/web/`에 가짜 대화 페이지(출처 카드가 먼저 뜨는 경우, 날씨 카드처럼 늦게 채워지는 경우, "응답이 도착했어요" 상태 문구, 사이드바 대화 목록, 전송 버튼 없는 입력창 등)와 시험 코드가 있다. 앱에 들어 있는 읽기 스크립트(`WebBroker.swift`)를 그대로 꺼내 크롬(Playwright)으로 돌린다. `cd tests/web && npm install && npm test`. CI에서도 돈다.
- **진단**: 웹 답변 아래의 "진단 복사" 또는 설정의 "마지막 웹 읽기 진단 복사"를 누르면 읽은 줄, 걸러낸 줄, 완료 판정 이유, 시간 기록이 클립보드에 복사된다. 읽기가 이상할 때 그 텍스트를 보내면 원인을 정확히 볼 수 있다.
- 가짜 페이지는 실제 사이트를 흉내 낸 것이라, 시험이 통과해도 실제 사이트에서 되는 것을 보장하지는 않는다.

## 라우팅 메모
- 영문 키워드는 단어 단위로 비교하고(`capital`이 `api`로 오분류되지 않음), `오늘/내일/지금` 같은 흔한 시간 단어는 실시간 정보 신호로 쓰지 않는다.
- 직전에 실패한 AI는 같은 조건이면 순위를 뒤로 미룬다(앱 실행 중에만 기억).
- 질문 중에는 현재 묻는 AI가 표시되고 "취소" 버튼으로 중단할 수 있다.
