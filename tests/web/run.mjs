// 앱(App/AIforMe/WebBroker.swift)에 들어 있는 읽기 스크립트를 그대로 꺼내서,
// 가짜 대화 페이지(mock-chat.html)의 여러 상황에서 답을 제대로 읽는지 확인한다.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const here = path.dirname(fileURLToPath(import.meta.url));
const { chromium } = createRequire(import.meta.url)('playwright');

const swift = fs.readFileSync(path.join(here, '../../App/AIforMe/WebBroker.swift'), 'utf8');
const m = swift.match(/private static let script = #"""\n([\s\S]*?)\n\s*"""#/);
if (!m) { console.error('WebBroker.swift에서 스크립트를 찾지 못했습니다.'); process.exit(2); }
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
const script = new AsyncFunction('mode', 'prompt', 'ts', 'selInput', 'selSend', 'selAnswer', m[1]);

const TS = 0.2;   // 시간 배율: 앱의 대기 시간과 가짜 페이지의 지연을 같이 줄여 빠르게 돈다.
const ANSWER = ['수원은 오늘 구름이 많고 최저 -1도, 최고 4도입니다.', '오후에는 강수확률이 20%입니다.', '외출 시 따뜻하게 입으세요.'];
// 답에 섞이면 안 되는 것(사이드바 목록, 상태/출처/대기 문구)
const FORBIDDEN = ['대화 목록', '어제 만든 playlist', '케이블 구매 문의', '아주대 노조 조사', '응답이 도착했어요', '응답 중',
  '응답된 메시지', 'ezday.co.kr', '(새 창 열림)', '출처 4건 더보기', '잠깐 쉬어가는 타임', '2026.12.01'];

const cases = [
  { name: 'simple', must: ANSWER },
  { name: 'contenteditable', must: ANSWER },
  { name: 'enter-only', must: ANSWER },
  { name: 'no-echo', must: ANSWER },
  { name: 'a11y-done', must: ANSWER, reason: 'done-signal' },
  { name: 'sources-first', must: ANSWER },
  { name: 'weather-card', must: ['시간별 예보', '17시', '2026-12-18 · 오전: 구름많음'], forbid: [] },
];

const browser = await chromium.launch();
let failed = 0;
for (const c of cases) {
  const page = await browser.newPage({ viewport: { width: 900, height: 700 } });
  await page.goto(`file://${path.join(here, 'mock-chat.html')}?scenario=${c.name}&ts=${TS}`);
  const prompt = '오늘 수원의 날씨는?';
  const t = Date.now();
  const r = await page.evaluate(async ([src, args]) => {
    const AF = Object.getPrototypeOf(async function () {}).constructor;
    return await new AF('mode', 'prompt', 'ts', 'selInput', 'selSend', 'selAnswer', src)(...args);
  }, [m[1], ['ask', prompt, TS, '', '', '']]);
  const sec = ((Date.now() - t) / 1000).toFixed(1);
  const problems = [];
  if (r.error) problems.push('오류: ' + r.error);
  const answer = r.answer || '';
  for (const s of c.must) if (!answer.includes(s)) problems.push(`빠짐: "${s}"`);
  for (const s of (c.forbid ?? FORBIDDEN)) if (answer.includes(s)) problems.push(`섞임: "${s}"`);
  if (c.reason && r.debug?.reason !== c.reason) problems.push(`완료 이유 ${r.debug?.reason} (기대 ${c.reason})`);
  if (problems.length) {
    failed++;
    console.log(`✗ ${c.name} (${sec}s, reason=${r.debug?.reason})\n    ${problems.join('\n    ')}\n    읽은 내용: ${JSON.stringify(answer)}`);
  } else {
    console.log(`✓ ${c.name} (${sec}s, reason=${r.debug?.reason})`);
  }
  await page.close();
}
await browser.close();
console.log(failed ? `\n${failed}개 실패` : '\n모두 통과');
process.exit(failed ? 1 : 0);
