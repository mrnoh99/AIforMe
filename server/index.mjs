import http from "node:http";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StreamableHTTPServerTransport } from "@modelcontextprotocol/sdk/server/streamableHttp.js";
import { z } from "zod";
import { classify, rank, CALLABLE } from "./router.mjs";

const PORT = Number(process.env.PORT ?? 8787);
const TOKEN = process.env.MCP_BEARER_TOKEN ?? "";          // 필수: 없으면 서버가 시작하지 않는다
const ANTHROPIC_KEY = process.env.ANTHROPIC_API_KEY ?? "";
const CLAUDE_MODEL = process.env.CLAUDE_MODEL ?? "claude-sonnet-5-5";

async function askClaude(prompt) {
  const r = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "content-type": "application/json", "x-api-key": ANTHROPIC_KEY, "anthropic-version": "2023-06-01" },
    body: JSON.stringify({ model: CLAUDE_MODEL, max_tokens: 2048, messages: [{ role: "user", content: prompt }] }),
  });
  if (!r.ok) throw new Error(`Anthropic HTTP ${r.status}`);
  const j = await r.json();
  return j.content.filter((b) => b.type === "text").map((b) => b.text).join("");
}

export function buildServer() {
  const s = new McpServer({ name: "aiforme", version: "0.1.0" });

  s.registerTool("classify_command",
    { description: "명령의 성격(기기 동작/코딩/추론/글쓰기/한국 문화/실시간 정보 등)을 분류하고 적합한 AI 순위를 돌려준다. 읽기 전용.",
      inputSchema: { command: z.string().min(1).max(4000) },
      annotations: { readOnlyHint: true } },
    async ({ command }) => {
      const c = classify(command);
      return { content: [{ type: "text", text: JSON.stringify({ ...c, ranking: rank(c.capability) }) }] };
    });

  s.registerTool("ask_best_ai",
    { description: "명령을 분류해 가장 적합한 AI를 고르고, 서버가 직접 호출할 수 있는 AI(현재 Claude)면 답까지 가져온다. 그렇지 않으면 추천만 돌려준다. 외부 API를 호출한다.",
      inputSchema: { command: z.string().min(1).max(4000) },
      annotations: { readOnlyHint: false, openWorldHint: true } },
    async ({ command }) => {
      const c = classify(command);
      const ranking = rank(c.capability);
      const target = ranking.find((p) => CALLABLE.has(p) && ANTHROPIC_KEY);
      if (!target) return { content: [{ type: "text", text: JSON.stringify({ ...c, ranking, answered: false, note: "서버가 호출할 수 있는 AI가 없어 추천만 합니다." }) }] };
      try {
        const answer = await askClaude(command);
        return { content: [{ type: "text", text: JSON.stringify({ ...c, ranking, answered: true, provider: target, answer }) }] };
      } catch (e) {
        return { isError: true, content: [{ type: "text", text: `호출 실패: ${e.message}` }] };
      }
    });
  return s;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  if (!TOKEN) { console.error("MCP_BEARER_TOKEN 환경변수가 필요합니다."); process.exit(1); }
  http.createServer(async (req, res) => {
    if (req.url !== "/mcp") { res.writeHead(404).end(); return; }
    if (req.headers.authorization !== `Bearer ${TOKEN}`) { res.writeHead(401).end("unauthorized"); return; }
    if (req.method !== "POST") { res.writeHead(405, { allow: "POST" }).end(); return; }
    let body = "";
    for await (const chunk of req) { body += chunk; if (body.length > 100_000) { res.writeHead(413).end(); return; } }
    const server = buildServer();
    const transport = new StreamableHTTPServerTransport({ sessionIdGenerator: undefined });
    res.on("close", () => { transport.close(); server.close(); });
    await server.connect(transport);
    await transport.handleRequest(req, res, JSON.parse(body || "{}"));
  }).listen(PORT, () => console.log(`aiforme MCP on :${PORT}/mcp`));
}
