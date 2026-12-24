# Mark Engine

Mark Code ka apna AI coding agent engine — OpenCode ki jagah, Dart me
in-process. Koi alag binary download nahi, koi alag server process nahi.

## Kya hai

| Hissa | File | Kaam |
|---|---|---|
| Agent loop | `loop/agent_loop.dart` | prompt → tool calls → execute → observe, repeat |
| State machine | `loop/state_machine.dart` | plan → execute → verify → done (skip nahi hota) |
| Strict rules | `loop/strict_rules.dart` | constitution — har turn par re-inject, compaction ke baad bhi |
| Validator | `loop/tool_call_validator.dart` | ghalat tool call execute nahi hoti, repair hint wapas |
| Providers | `providers/` | OpenAI-compatible adapter + OpenRouter + catalog (BYOK) |
| Tools | `tools/` | read/write/edit/list/search/run_command + permission gate |
| MCP | `mcp/` | remote HTTP + OAuth (PKCE, tokens secure storage me) aur local stdio (proot process); config me sirf `{env:NAME}` references, purani plaintext entries khud migrate hoti hain |
| LSP + codesearch | `tools/lsp_tool.dart`, `tools/extra_tools.dart` | language server queries (definition/references/hover/symbols/call hierarchy) + Exa code context |
| Verify loop | `verify/verify_loop.dart` | analyze/test/build — fail ho to fix karke dobara |
| Memory | `memory/engine_memory.dart` | user/project facts + decisions, har run me yaad |
| Design | `design/` | Astryx foundations (tokens) + app-builder prompt |
| App builder | `app_builder/app_builder.dart` | single prompt → brief → plan → build → verify |
| Compat server | `server/compat_server.dart` | OpenCode-compatible HTTP+SSE (127.0.0.1:4096) |
| Bash policy | `tools/bash_policy.dart` | khatarnak command approval, tabah-kun block (compound/sudo ke peeche bhi) |
| Hooks | `loop/tool_hooks.dart` | pre/post tool hooks — Dart callbacks + user ki `hooks.json` (workspace se bahar) |
| Checkpoint | `tools/checkpoint.dart` | write/edit/patch se pehle snapshot `.mark/checkpoints/`, `checkpoint` tool se undo |
| Plugins | `plugins/plugin_loader.dart` | `<name>/plugin.json` bundle — skills + hooks + MCP config |
| Scheduler | `loop/agent_loop.dart` | tool metadata (`isConcurrencySafe`) se parallel batches, baaqi barrier |

## Providers (BYOK)

Key user ki hoti hai, secure storage me rehti hai, kabhi log nahi hoti.
Test ke liye OpenRouter (`openrouter/free` model). Catalog me Groq,
DeepSeek, OpenAI, xAI, Mistral, Together, Fireworks, Cerebras, Moonshot,
Z.ai aur Ollama (local) hain — sab OpenAI-compatible adapter se chalte
hain. Anthropic aur Gemini ke native adapters Phase 2 me (abhi OpenRouter
se unke models chal sakte hain).

Free tiers badalte rehte hain — engine kisi ek provider par depend nahi
karta. `OpenRouterProvider.fetchFreeModels()` live `:free` list laata hai.

## Design system (Astryx)

Meta Astryx (MIT, React) ke components Flutter me nahi chalte, is liye
hum uski foundations lete hain: token categories, light/dark stops aur
8 themes — sirf data, koi dependency nahi. React-web output ke liye agent
Astryx components istemal karta hai (`astryxComponentMap` dekho).

## Compat server

`MarkEngineServer` OpenCode ka HTTP+SSE protocol implement karta hai
(`packages/protocol/openapi.json` spec ke mutabiq, MIT). maujooda
Flutter client (`lib/services/opencode/opencode_client.dart`) bina change
ke is se baat karta hai. Engine select karne ke liye
`lib/services/engine_selector.dart` dekho.

## Tests

`test/engine/engine_test.dart` — validator, state machine, SSE parsing,
tokens.
