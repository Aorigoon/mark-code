// Mark `connect_provider` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Shows an AI provider card in the Mark chat (logo, name, API key field,
// Connect). The user pastes the key there; Mark saves it with the same logic as
// Settings > Providers (PUT /auth/<id>). This tool only waits until the
// provider shows as connected, or the user cancels. It never sees the key.
import { tool } from "@opencode-ai/plugin"
import { existsSync, readFileSync } from "fs"

const SERVER = "http://127.0.0.1:4096"
const AUTH = "/root/.local/share/opencode/auth.json"
const BRIDGE = "/root/.mui/bridge"

async function catalog(): Promise<{ all: { id: string; name: string }[]; connected: string[] } | null> {
  try {
    const r = await fetch(`${SERVER}/provider`, { signal: AbortSignal.timeout(5000) })
    if (!r.ok) return null
    const j: any = await r.json()
    return {
      all: (j.all ?? []).map((p: any) => ({ id: String(p.id), name: String(p.name ?? p.id) })),
      connected: (j.connected ?? []).map(String),
    }
  } catch {
    return null
  }
}

function inAuthFile(id: string) {
  try {
    return existsSync(AUTH) && id in JSON.parse(readFileSync(AUTH, "utf8"))
  } catch {
    return false
  }
}

/// The card writes ~/.mui/bridge/connect_provider-<id>.json when the user acts.
function answer(id: string, since: number): { status: string; detail?: string } | null {
  const f = `${BRIDGE}/connect_provider-${id.replace(/[^a-zA-Z0-9_.-]/g, "_")}.json`
  try {
    if (!existsSync(f)) return null
    const j = JSON.parse(readFileSync(f, "utf8"))
    return Number(j.ts ?? 0) >= since ? j : null
  } catch {
    return null
  }
}

export default tool({
  description:
    "Connect an AI model provider so its models appear in the model picker. Mark shows a card with an API key field; you never see the key. Pass the provider id (openai, anthropic, google, openrouter, deepseek, mistral, groq, xai, ...).",
  args: {
    provider: tool.schema.string().describe("OpenCode provider id, e.g. 'openai', 'anthropic', 'openrouter', 'google'"),
    reason: tool.schema.string().optional().describe("One short line shown on the card, e.g. 'To use GPT-5 in this chat'"),
    wait_seconds: tool.schema.number().optional().describe("How long to wait for the user (default 600)"),
  },
  async execute(args) {
    const id = args.provider.trim().toLowerCase()
    const since = Date.now() - 2000
    const cat = await catalog()
    if (cat && cat.all.length && !cat.all.some((p) => p.id === id)) {
      const close = cat.all
        .filter((p) => p.id.includes(id) || id.includes(p.id) || p.name.toLowerCase().includes(id))
        .map((p) => p.id)
        .slice(0, 8)
      return JSON.stringify({
        provider: id,
        connected: false,
        error: "Unknown provider id. The card cannot be shown.",
        did_you_mean: close,
        note: "Call connect_provider again with one of the ids above, or add a custom provider in opencode.json (see AGENTS.md).",
      })
    }
    const name = cat?.all.find((p) => p.id === id)?.name ?? id
    const isConnected = async () => (await catalog())?.connected.includes(id) || inAuthFile(id)
    if (cat?.connected.includes(id)) {
      return JSON.stringify({
        provider: id,
        name,
        connected: true,
        note: `${name} is already connected; its models are in the model picker. The card lets the user replace the key if they want.`,
      })
    }
    const deadline = Date.now() + (args.wait_seconds ?? 600) * 1000
    while (Date.now() < deadline) {
      const a = answer(id, since)
      if (a && a.status !== "connected") {
        return JSON.stringify({
          provider: id,
          name,
          connected: false,
          status: a.status,
          detail: a.detail ?? null,
          note: a.status === "cancelled" ? "The user closed the card without connecting." : "Connecting failed.",
        })
      }
      if (a?.status === "connected" || (await isConnected())) {
        return JSON.stringify({
          provider: id,
          name,
          connected: true,
          note: `${name} is connected. Its models now show in Settings > Models and the model picker.`,
        })
      }
      await Bun.sleep(1500)
    }
    return JSON.stringify({
      provider: id,
      name,
      connected: false,
      status: "waiting",
      note: "The user has not connected it yet. Tell them to paste the key in the card and tap Connect, then continue when they say so.",
    })
  },
})
