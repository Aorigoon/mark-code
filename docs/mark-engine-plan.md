# Mark Engine — Architecture Plan

> Status: v1 implemented (2026-11-12). Engine library + compat server +
> app builder maujood hain. Wiring aur baaqi providers Phase 2 me.

## Maqsad

OpenCode ki jagah apna halka AI coding agent — Dart me in-process,
mobile + desktop dono par. Koi binary download nahi, koi alag server
nahi. Model BYOK (user apni key lagata hai), is liye Mark ko inference
ka $0 kharcha hai.

## Kya seekha (open-source study)

### OpenCode (anomalyco/opencode, MIT, 226k stars) — gehra study hua

- Monorepo (TypeScript/Bun): `packages/ai` (loop, providers, tools),
  `packages/core` (agent, session, permission, MCP, skills),
  `packages/server` (HTTP API + SSE), `packages/protocol/openapi.json`
  (poora API spec — Mark Engine ka compat server isi par bana hai).
- 75 provider files — lekin 2 generic adapters (`openai-compatible`,
  `anthropic-compatible`) se 80% cover hote hain. Mark Engine ne yehi
  tareeqa apnaya hai.
- Loop: prompt → tool calls → execute → observe, SSE par live events,
  permission gates, subagents, compaction.
- Seekhne wali cheez: protocol-compatible hona (client ko farq na pare)
  aur provider abstraction. Na seekhne wali: itna bara TypeScript
  monorepo mobile par nahi chalta — Dart me dobara likhna zaroori tha.

### Hark Pro (hark.com) — public analysis (code closed hai)

- Do hisse: chat assistant (plan) + Handoff cloud computer (execute).
- Single-prompt app building ka raaz: frontier model + plan-then-execute
  + observe-and-fix loop. APK me loop engine nahi hota — server par
  hota hai. Is liye Mark Engine ka app-builder mode yehi pipeline
  implement karta hai.
- Hark open source NAHI hai; Terms me reverse engineering mana hai.
  Koi code copy nahi kiya gaya — sirf public design seekha gaya hai.

### Study queue (abhi baaqi hai)

- MausBot (Apache 2.0, app + harness GitHub par) — open-source
  personal agent, loop design parhne ke liye.
- Cline, Aider, Goose — agent loop ke mukhtalif tareeqe.

## Architecture

```
Flutter app (chat UI, terminal, projects — maujooda mark-app code)
        │  HTTP + SSE (127.0.0.1:4096, OpenCode-compatible)
        ▼
MarkEngineServer (lib/engine/server/compat_server.dart)
        │  sessions, events
        ▼
AgentLoop ──► ChatProvider (OpenRouter / Groq / ...) ──► LLM API (BYOK)
   │  ▲
   │  │  tool calls + results
   ▼  │
Tools (read/write/edit/list/search/run_command) + PermissionGate
   │
   ▼
VerifyLoop (analyze/test/build) ──► fail ho to fix karke dobara
```

### Strict engine (rules bhoolne ka hal)

1. Har request par system prompt + constitution dobara bheja jata hai.
2. Tool calls JSON Schema se validate hote hain; ghalat call execute
   nahi hoti — repair hint wapas jata hai.
3. State machine: plan → execute → verify → done. Koi phase skip
   nahi hota.
4. Compaction ke baad constitution dobara inject hota hai.
5. Permission gate: khatarnak tools par user approval.
6. Verify loop: kaam tab khatam jab checks pass hon.

### Muse jaisa behavior (Constitution me encoded)

- Read before write, verify before claim.
- Plan multi-step work, one change at a time.
- Never drop work; ask only when blocked.
- Say what you do not know; keep secrets secret.
- Design tokens istemal karo; Lucide icons only.

## Design system — Astryx

Meta Astryx (MIT, React 19 + StyleX, 150+ components, 7+ themes,
CLI + MCP, beta) ke components Flutter me nahi chalte. Is liye:

- Flutter apps: Astryx foundations (token categories, light/dark
  stops, 8 themes) ka halka port — sirf data, koi dependency nahi
  (`lib/engine/design/design_tokens.dart`).
- React-web apps: agent Astryx components istemal karta hai
  (`@astryxdesign/core`).
- App builder har output me tokens lagata hai — isi se design
  consistent aur achhi hoti hai.

## Phases

- [x] Phase 0 — Study (OpenCode source, providers, Hark public).
- [x] Phase 1 — Engine v1: loop, strict rules, providers (OpenRouter
  + OpenAI-compatible catalog), tools, verify loop, memory, design
  tokens, app builder, compat server. Tests shaamil.
- [x] Phase 1.5 — Message pipeline fix (2026-11-13): SSE `{type,
  properties}` envelope + flush, `message.updated`/`info` keys, model
  Map parse (pehle String cast crash karta tha), `_runPrompt` try/catch
  + hamesha `session.idle`, history `[{info, parts}]` list, /session/status,
  PATCH rename, abort, /agent, /command, /mcp. 33 engine tests.
- [x] Phase 1.5 — OpenCode provider parity (2026-11-13): catalog 14 se
  **239 providers** (OpenCode dev + live models.dev, 215 chat-ready);
  models models.dev catalog se (8,570 chat models, 24h cache, background
  fetch) + connected providers ke liye live `/models` merge. Native
  adapters abhi baaqi hain (neeche).
- [x] Phase 1.6 — Persistence + Working-stuck fix (2026-11-13): sessions
  + messages `sessions.json` me save hote hain (atomic write, restart
  par load; kharab file server ko nahi rokta); pehle message se title
  banta hai. LLM stream par stall timeout (60s beech me chup) +
  first-byte timeout (120s) + run backstop (15 min) — Working kabhi
  atak kar nahi rehta. Abort ab asli cancel hai (provider stream band +
  loop rukta hai). Reasoning deltas thinking block me dikhte hain
  (`reasoning_content`). Model sheet me sirf connected providers ke
  models. 42 engine tests.
- [x] Phase 1.6b — Models page fix (2026-11-13): asal Models page
  (Settings > Models, `models_screen.dart`) me bhi connected-only filter
  — pehle sirf picker sheet fix ki thi, page reh gaya tha (Zain ne
  uninstall + reinstall karke pakra). Server bhi ab sirf connected
  providers ko models deta hai (`_providerCatalogJson` me gate) taake
  koi bhi UI unconnected models na dikha sake; `/provider` ka jawab
  bhi chhota hua. Version 1.43.1+139 (har release par bump — v4/v5 ka
  ek hi version hone se farq pata nahi chalta tha). 43 engine tests.
- [x] Phase 1.7 — Live events ka fallback (2026-11-13): bheja hua message
  SSE event kho jane par gayab rehta tha (dobara kholne par hi dikhta
  tha); Working bhi atka rehta tha kyun ke `session.idle` kho jata tha
  aur watchdog khatam shuda run ko dobara shuru kar deta tha. Fix:
  (1) prompt_async ka 201 jawab banaya hua user message deta hai, send()
  use foran store me lagata hai (SSE par bharosa khatam); (2) abort()
  Working foran band karta hai (local idle) aur watchdog ko user-stop
  batata hai — user ke stop ke baad watchdog note nahi bhejta;
  (3) SSE connect par server `server.connected` bhejta hai, client
  sessions + busy chats ke messages dobara parhta hai; (4) live /models
  me na ho to catalog model prune ho jata hai (mare hue free models
  picker me nahi dikhte); (5) model-404 error par hint (doosra model
  chuno). Version 1.43.2+140. 45 engine tests.
- [x] Phase 1.8 — Environment knowledge + stall recovery (2026-11-13):
  (1) Settings footer ka hardcoded "Mark 1.42.1" khatam — ab
  package_info_plus se asal version + build dikhta hai;
  (2) file tools guest-absolute paths (/root/projects/...) samajhte
  hain — ToolContext me guestWorkspaceDir, _resolve host path me
  badalta hai (security check barkarar); contextFactory workspace
  pehle se bana deta hai; (3) system prompt me ENVIRONMENT block —
  proot Ubuntu on Android, no TTY, minimal rootfs (python/node/git/
  curl nahi — which se check, apt-get -y se install), path rules;
  run_command + file tools ki descriptions bhi update; (4) loop
  stall/transient error (Timeout, 5xx, 429) par run nahi maarta —
  aadha text + continue note ke saath dobara request karta hai
  (max 3 recoveries, watchdog ka 150s intezar nahi); 404/auth
  foran error. Version 1.43.3+141. 52 engine tests.
- [x] Phase 1.9 — Rollback + startup hang + stop-during-tool (2026-11-13):
  (1) stall recovery ab aadha text UI se rollback karta hai
  (AgentTextRollbackEvent, text + reasoning) aur model jawab SHURU SE
  dobara likhta hai — "continue" par kamzor model wahi baat dohra
  deta tha (duplicate paragraph); aadha text history me bhi nahi
  jata; (2) models.dev 10MB catalog ka parse background isolate me
  (Isolate.run) — pehle main isolate par seconds tak UI freeze hota
  tha, app start par Settings waghera hang lagti thi; (3) tool
  chalte hue cancel ho sakta hai (runCancellable, 500ms poll) —
  stop dabane ke baad 120s ka command background me nahi chalta.
  Version 1.43.4+142. 54 engine tests.
- [x] Phase 1.10 — OpenCode loop parity (2026-11-13, report
  `~/workspace/mark-code-opencode-analysis/loop-comparison.md`, OpenCode
  dev @ 71d63d4): (1) `finish: length` handle — kati reply par continue
  note (max 2), maxTokens har request par model ke catalog limit se
  bachi window me fit; (2) asli compaction wired — chhote model se
  structured summary + 40% verbatim tail (user-boundary cut), budget
  model ki asal window se (85%), overflow (400 too long) par compact +
  retry (max 2); (3) stall timeout 60s -> 180s (reasoning models 1-3
  minute chup sochte hain), retry 3 -> 5 exponential backoff (2/4/8/16/
  30s cap), unknown errors bhi retry; watchdog modelStuckAfter 150s ->
  240s; (4) tool descriptions OpenCode-style detailed, naye `glob` +
  `todo` tools, edit unique-match + fuzzy retry, search regex + path,
  read default 1000 lines, run_command workdir; (5) app-build request
  AppBuilder se route (brief + Astryx prompt + toolchain-aware verify
  + fix rounds), clarify-before-build rule; bonus: max-steps par
  aakhri no-tools summary turn, bara tool output `.mark/tool-output/`
  file me + path, model fallback (404 -> openrouter/free ek dafa),
  environment me aaj ki date, AGENTS.md auto-inject. Baaki (Phase 2):
  parallel tools, question tool (client UI chahiye), subagents,
  snapshots, prompt caching, resource permissions. Version 1.43.5+143.
  67 engine tests.
- [x] Phase 1.11 — OpenCode-style ask_user (2026-11-13): naya `ask_user`
  tool (input {question, detail?, options: [{label, description?,
  style?, mode?}]}; options normalize + JSON output taake client card
  normalize shuda version se render kare; khaali sawal fail). Loop
  ask_user ke baad turn `waiting_user` par khatam karta hai — model
  apne sawal ka jawab khud nahi de sakta; client ka purana AskUserCard
  + answerAsk + watchdog exclusion bina kisi client change ke kaam
  karte hain. Constitution: 'Ask with the tool' rule. AppBuilder
  waiting_user par verify skip karta hai (awaitingUser, server is ko
  done samajhta hai). Khaali jawab par ek dafa nudge (cap 1) — run
  beech me chup-chaap rukne ka fix (v10 me expense tracker run
  write_file error ke baad isi tarah ruka tha). Path error ab workspace
  + sahi forms ke saath. (2) **Continuation routing**: "continue" /
  "live link do" / "preview dikhao" jaise turn bhi AppBuilder se
  guzarte hain (verify ke saath) jab history me app-build request ho —
  asal request brief ke liye history se li jati hai
  (`isAppBuildContinuation` / `originalBuildRequest`). (3) **Live
  preview**: naya `start_server` tool + `PreviewServer` (ephemeral
  localhost port par workspace ki static files serve karta hai,
  traversal guard ke saath) — client ka purana live preview card
  (WebView) is ke output se khud khul jata hai, koi client change
  nahi. Constitution: 'Act, don\'t announce' + 'Preview, no deploy
  promise' rules. (4) **Parallel runs**: beech me message aane par
  doosra run parallel chalta hai (pehla kaam jaari rehta hai) —
  `_activeRuns` ab list hai, idle tabhi jab aakhri run khatam ho,
  abort saare runs rokta hai; composer me busy me bhi Send dikhta
  hai (Stop ke saath). (5) **connect_provider tool**: client ka
  purana ProviderConnectCard (key field + Connect) engine se
  chalta hai — tool ChatBridge file ka intezar karta hai (10 min,
  `timeoutOverride`), pehle se connected ho to foran wapas.
  Constitution: 'Connect' rule. (6) **Clean UI**: run chalte hue
  steps inline nahi — sirf jawab + chhoti chip (chal raha command
  + count); tap par Commands page (live list, har row se StepPage).
  (7) **OpenCode tools port**: purane assets/opencode .ts tools engine
  me laaye — browser (app ke 4097 bridge se, open/read/click/type/
  type_secret/capture_secret/scroll/back/wait/handoff; sessionId se
  ownership), request_secret (secrets.env check + bridge wait, login
  ko dono fields), verify_prompt (number/approve/code, bridge wait),
  schedule_task (validation + bridge wait + mirror), send_file,
  show_card, ui_card, wikipedia (free, no key), set_watchdog
  (watchdog.json likhta hai, client har ~9s parhta hai). Shared
  bridge helpers: bridgeSlug, readBridgeAnswer, prootRootFromBridge.
  Constitution: Browser, Secrets, Files-aur-links rules. (8) **Self-
  update + restart**: add_provider tool (custom OpenAI-compatible
  provider — file `<proot-root>/.mark/custom_providers.json` me,
  CustomProviders.load/upsert/remove; key `{secret:NAME}` ya literal
  (SecretStore me encrypted, kabhi output me nahi); remove bhi) +
  ProviderRegistry.build pehle custom dekhta hai (NOTE: registry
  regenerate karo to ye merge wapas lagana) + server start/dispose
  par load + catalog/auth me custom shamil + POST /instance/dispose
  (pehle tha hi nahi — reload flag lagta tha lekin server kuch nahi
  karta tha) + restart_engine tool (reload-engine flag chhoota hai;
  ChatBridge jab koi chat busy nahi hoti tab dispose call karta hai).
  ToolContext.saveSecret callback (engine_selector → SecretStore).
  Constitution: Self-update rule. (9) **Subagents + safety alarms**:
  task tool (OpenCode shakal: description + prompt; nested AgentLoop,
  15 steps, apni provider instance via providerFactory, depth 1 —
  nested loop ko factory nahi milti; subagentTools() me interactive
  aur self-mutating tools nahi) + loop me parallel tasks (ek step ki
  saari calls task hon to Future.wait se parallel; result events me
  callId aa gaya, server parts ko call id se map karta hai — naam se
  nahi) + wake_alarms tool (set/clear; bridge req file + 40s response
  wait, warna queued; sessionId + guest dir bhejta hai). truncateWithFile
  ka naam ab call id se (parallel calls takraayein nahi). Constitution:
  Subagents + Safety alarms rules.
- [x] Phase 1.11f — Modes + skills + custom tools + MCP + media
  (2026-11-13, Zain: "saare"): Modes — client prompt ke saath `agent`
  bhejta hai (chat/search/app-dev/website/media/plan + 11 built-in
  agents); ModeConfig (modes/mode_config.dart) hidayat + tool filter +
  AppBuilder platform (website → react-web) + allowsBuilding gate
  (read-only/talk-only modes me AppBuilder band). Skills —
  SKILL.md loader (skills/skill_loader.dart) + use_skill tool + skill
  list system prompt me. Custom tools — mark_tools port
  (list/read/create/delete; TOOL.md + scripts; .builtin.json se
  built-in block). MCP — asli Streamable HTTP client
  (mcp/mcp_client.dart: initialize → tools/list → tools/call, JSON +
  SSE, Mcp-Session-Id) + McpManager (parallel connect, per-server
  status) + mcp_<server>_<tool> dynamic tools + GET /mcp (asal
  status) + POST /mcp (live add) + POST /mcp/:name/disconnect +
  add_mcp tool ({secret:NAME} resolve karke config likhta hai).
  Local (stdio) servers supported NAHI (phone par node nahi) —
  status me "unsupported". Media — generate_image (Imagen 4) +
  generate_video (Veo 3 fast, polling, 12 min timeout) tools;
  GEMINI_API_KEY getSecret callback se (SecretStore); outputs
  workspace/media/ me. Constitution: Modes + Skills + Custom tools +
  MCP + Media rules. Version 1.43.6+144. 111 engine tests.
- [x] Phase 1.11g — Self-creation: agents + MCP servers (2026-11-13,
  Zain: "AI khud code/agent/tool/MCP server banaye"; OpenCode ka
  source analyze karke hamara khud likha — copy nahi): custom agents
  — .md files (agents/ dir; frontmatter description/mode/permission
  + body; permission OpenCode tool names se map hoti hai;
  CustomAgents store, server start + dispose par load; ModeConfig
  fallback; built-in names override nahi hote) + create_agent tool
  + GET /agent asal list (built-in + custom). MCP server banana —
  mcp-server skill (SKILL.md + template_server.py, Python stdlib
  HTTP server, template live verify: initialize/list/call OK) +
  add_mcp se connect; server sirf proot chalne tak zinda rehta hai.
  Tools banana pehle se tha (mark_tools + tool-maker skill); code
  banana pehle se tha (write/edit/AppBuilder). Version 1.43.6+144.
  117 engine tests.
- [x] Phase 1.11h — Custom MCP user flow (2026-11-13, Zain: "bas
  naam + URL + token, JSON me store"): engine ka /mcp jawab
  OpenCode ki shakal se match nahi karta tha (POST `{ok, server}`
  deta tha, status `connected (N tools)` hota tha) — McpService.add
  is liye kabhi connected nahi manta aur config kabhi save nahi
  hoti. Fix: status sirf `connected`/`failed`/`disabled` (error
  alag field me), POST /mcp status map wapas deta hai, `enabled:
  false` respect hota hai (toggle kaam karta hai). Sheet remote-only
  (local tab hata diya — phone par chal hi nahi sakta), Access
  token ka alag field (Bearer header banta hai), URL validation.
  Version 1.43.6+144. 119 engine tests.
- [ ] Phase 2 — Wiring: engine selector se app me Mark Engine on/off;
  proot command runner (mobile shell tools); native adapters: Anthropic,
  Gemini, Bedrock (SigV4), Azure, Vertex, Cloudflare x2, AISDK x7,
  Anthropic-compatible x3; OAuth flows (ChatGPT, Claude Agent);
  template-URL providers ka setup (Databricks, Neon, ...).
- [ ] Phase 3 — Visual verify (screenshot → critique → fix);
  local (stdio) MCP servers (proot me node chahiye — bada kaam);
  general parallel tool execution (abhi sirf all-task steps
  parallel hain).
- [ ] Phase 4 — APK me engine default; OpenCode binary hatao; Linux +
  Windows desktop (native runner, Ollama local models).

## Free providers (Nov 2026 check)

| Provider | Free tier | Note |
|---|---|---|
| OpenRouter `:free` | 20/min, 50/day ($10 credits par 1,000/day) | List badalti hai |
| Groq | 30/min, 1,000/day, 200K tokens/day | Token cap asal ceiling |
| Gemini API | Flash ~20/day | Practically band |
| Ollama (local) | Unlimited, offline | Desktop par |
| OpenCode Zen free | Generous, lekin OpenCode-only + limited-time | Mark istemal nahi karta |

Free tiers churn hote hain — engine kisi ek par depend nahi karta.
