# Mark Code

Linux environment (proot + Ubuntu rootfs) for Android with a built-in AI agent, built with Flutter.

The agent is **Mark Engine** — our own AI coding agent, written in Dart, running in-process
inside the app (no separate binary download). It speaks the OpenCode HTTP + SSE protocol on
`127.0.0.1:4096`, so the existing Flutter client works unchanged. OpenCode remains as a
fallback engine (Server screen → engine switch).

- **BYOK**: the engine uses your own API key (OpenRouter by default for testing).
  Save it in Settings → Secrets as `OPENROUTER_API_KEY` (Android Keystore-encrypted).
  Mark pays $0 for inference.
- **Strict engine**: plan → execute → verify → done state machine, tool-call
  validation, constitution re-injected every turn and after compaction.
- **App builder mode**: one prompt → design brief → plan → build → verify loop.
  Designs use Meta Astryx foundations (tokens, 8 themes) — see
  `lib/engine/design/`.
- **Verify loop**: every change is checked (analyze/test/build); failures go
  back to the agent for fixing, again and again until green.

Architecture plan: `docs/mark-engine-plan.md`. Engine docs: `lib/engine/README.md`.

(The Dart package is still named `termoox` and the method channel is `termoox/app_icon`, so nothing breaks.
Renaming to `mark_code` is a planned Phase 2 step.)

## Project layout

```
lib/
  main.dart                      entry point (+ third-party license registration)
  app.dart                       MaterialApp ("Mui")
  core/theme/                    colors + terminal palette
  core/widgets/animated_mascot/  animated mascot (mascot.dart: idle/thinking/typing/success/error) + companions (companion.dart); see its README.md
  models/                        PtySession
  services/
    bootstrap_service.dart       proot/rootfs bootstrap (shared, runs once)
    proot_runner.dart            shared proot args/env; one-shot + long-running commands in Linux
    pty_launcher.dart            terminal PTY (uses ProotRunner)
    log_hub.dart                 named log buffers (server / dev / build)
    opencode/
      opencode_client.dart       typed HTTP client for every endpoint used
      sse_event_stream.dart      GET /event SSE parser + auto-reconnect
      opencode_server_manager.dart  install / start / stop / health-check `opencode serve`
      opencode_settings.dart     base URL, default model, agent, auto-start (shared_preferences)
      models/                    Session, Message, Part (text/reasoning/tool/file/step/subtask), Provider/Model, Agent, Command, MCP, FileDiff, Event
  features/
    shell/                       app shell: top bar (Home · Chat | Projects · avatar), history drawer,
                                 first-launch bootstrap screen, terminal host (terminal opens from Settings)
    agent/                       ChatView (empty state, messages, inline engine setup card), composer/ (pill input,
                                 "+" sheet, attachments), modes.dart, state (SessionStore + AgentController), widgets, genui/
    projects/                    folders under /root/projects, each with its own scoped chats
    scheduled/                   daily scheduled prompts (run while the app is open)
    terminal/                    terminal screen, header mic = speech-to-text into the input line (voice_input.dart)
    connectors/                  GitHub (gh), Cloudflare (wrangler), Tavily (MCP), Browser, Supabase (MCP)
    mcp/                         MCP list/add/remove (POST /mcp + ~/.config/opencode/opencode.json)
    settings/                    server, providers (BYOK), about/credits
    skills/                      SKILL.md + agent markdown browser/editor
    logs/                        server / dev servers / builds log tabs
    preview/                     in-app WebView (back / refresh / URL bar)
    system_monitor/              live CPU (per core, 60 s chart), RAM/swap, storage, battery, temperature,
                                 network, OpenCode engine, top processes, device info
assets/
  mascot/                        mui.png (main mascot image)
  opencode/ui_card.ts            custom OpenCode tool copied to ~/.config/opencode/tools/ui_card.ts
  proot, loader*, *.so           proot runtime
  ubuntu-rootfs.tar.bin          Ubuntu rootfs (gzipped tar, .bin naam — Flutter 3.50 .gz assets ko gunzip kar deta hai), extracted on first launch
third_party/opencode/            MIT license of OpenCode
LICENSE, THIRD_PARTY_NOTICES.md  project license + third-party notices
android_overrides/               MainActivity: pinShortcut on `termoox/app_icon`, device stats on `termoox/system`
tool/configure_android.py        patches the CI-generated android/ folder
```

## Agent architecture

- **Server**: `OpenCodeServerManager` downloads `opencode-linux-arm64.tar.gz` from the GitHub release with
  `dart:io` (resumable, real progress), unpacks it to `/usr/local/bin/opencode` inside the rootfs, verifies it with
  `opencode --version` (falls back to the musl build), then runs `/usr/local/bin/opencode serve` through proot and
  polls `GET /global/health`. One attempt per start; failures show an error with Retry (no retry loops).
- **Modes**: Chat / Web search / Develop apps / Build website are OpenCode markdown agents written to
  `~/.config/opencode/agents/{chat,search,app-dev,website}.md` on every start (`mui_agents.dart`); the chosen one is
  sent as `agent` in the prompt body.
- **Projects**: requests carry `?directory=/root/projects/<name>`; sessions are filtered by their `directory`.
- **Live updates**: `SseEventStream` subscribes to `GET /event`; `SessionStore` applies `session.*`, `message.*`,
  `message.part.*` and `permission.*` events and coalesces redraws (~25 fps) while text streams.
- **Sending**: `POST /session/:id/prompt_async` (returns immediately; output arrives over SSE).

### Generative UI cards (`ui_card` convention)

The app copies `assets/opencode/ui_card.ts` to `~/.config/opencode/tools/ui_card.ts`, giving the model a tool named
`ui_card`. Its result is JSON:

```json
{"ui_card": 1, "type": "open_preview", "title": "App ready", "description": "…", "url": "http://127.0.0.1:5173"}
```

| type | extra field | button |
|---|---|---|
| `connect_github` | – | runs `gh auth login --web`, shows the device code |
| `connect_cloudflare` | – | runs `wrangler login --browser=false`, shows the URL |
| `add_api_key` | `provider` | opens the provider key dialog (`PUT /auth/:id`) |
| `open_preview` | `url` | opens the in-app WebView |
| `install_apk` | `path` (Linux path) | opens the APK with the system installer |
| `info` | – | no button |

The same JSON inside a fenced block tagged `ui_card` in assistant text is also rendered as a card.

### Sub-agents

`task` tool parts are "helpers". The chat shows a pill (“N helpers kaam kar rahe hain”) that opens a draggable sheet
with each helper's status, reasoning, tool calls and result (child session from the tool metadata, else
`GET /session/:id/children`).

## Build

GitHub Actions (`.github/workflows/build.yml`) runs `flutter create .`, then `tool/configure_android.py`, then builds a
signed release APK. The configure script adds `usesCleartextTraffic` (http to 127.0.0.1), `REQUEST_INSTALL_PACKAGES`,
`INSTALL_SHORTCUT` and `androidx.core` (pinned shortcuts). Requires Dart ≥ 3.12 (Flutter stable from 2026).

## Adding an app icon

1. Add a 512x512 PNG to `assets/icons/<name>.png`
2. Add the name to `ICONS` in `tool/configure_android.py`, `icons` in `android_overrides/MainActivity.kt`, and `AppIconService.options`

## Credits

- OpenCode — MIT — https://github.com/anomalyco/opencode
