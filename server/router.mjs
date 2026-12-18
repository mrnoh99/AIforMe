// Sources/AIRouterCore/Router.swift 의 규칙 분류와 점수표를 서버용으로 옮긴 것. 둘을 함께 수정할 것.
export const KEYWORDS = {
  deviceAction: ["알람","타이머","전화","문자 보내","메시지 보내","볼륨","밝기","와이파이","블루투스","손전등","음악 틀","재생해","일정 추가","미리 알림","리마인더","set an alarm","set a timer","call ","turn on","turn off","remind me"],
  coding: ["코드","함수","버그","에러","컴파일","스위프트","파이썬","자바스크립트","정규식","api","sql","swift","python","javascript","typescript","bug","compile","refactor","```"],
  reasoning: ["증명","계산","수학","논리","분석","비교해","장단점","왜 그런","추론","확률","prove","calculate","analyze","compare","why does"],
  writing: ["써줘","작성해","요약","번역","이메일","메일 써","자기소개서","보고서","다듬어","교정","summarize","translate","rewrite","draft","proofread"],
  koreanCulture: ["한국","서울","부산","맛집","사자성어","속담","한글","명절","추석","설날","한복","수능","공공기관","행정","민원","세금","연말정산"],
  realtimeInfo: ["날씨","뉴스","주가","환율","오늘","내일","지금","최신","실시간","경기 결과","weather","news","stock","latest","today"],
  imageUnderstanding: ["이미지","사진","그림","스크린샷","image","photo","screenshot"],
};

export const TABLE = {
  siri: { deviceAction: 10 },
  skt: { koreanCulture: 8, generalChat: 4 },
  kakao: { koreanCulture: 8, generalChat: 4 },
  kt: { koreanCulture: 8, generalChat: 4 },
  muse: { realtimeInfo: 6, imageUnderstanding: 5, generalChat: 3, writing: 3, reasoning: 3, coding: 3 },
  claude: { coding: 10, reasoning: 9, writing: 9, generalChat: 8, imageUnderstanding: 7, koreanCulture: 6 },
};
const ORDER = Object.keys(TABLE);
// 이 서버가 직접 답을 만들 수 있는 AI. 나머지는 추천만 한다(앱 핸드오프라 서버에서 호출 불가).
export const CALLABLE = new Set(["claude"]);

export function classify(prompt) {
  const text = prompt.toLowerCase();
  let best = ["generalChat", 0], total = 0;
  for (const [cap, words] of Object.entries(KEYWORDS)) {
    const hits = words.filter((w) => text.includes(w)).length;
    total += hits;
    if (hits > best[1] || (hits === best[1] && hits > 0 && cap === "deviceAction")) best = [cap, hits];
  }
  if (best[1] === 0) return { capability: "generalChat", confidence: 0 };
  return { capability: best[0], confidence: best[1] / Math.max(total, 1) };
}

export function rank(capability) {
  return ORDER.filter((p) => (TABLE[p][capability] ?? 0) > 0).sort(
    (a, b) => TABLE[b][capability] - TABLE[a][capability] || ORDER.indexOf(a) - ORDER.indexOf(b));
}
