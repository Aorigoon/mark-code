// Mark `add_mcp` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Adds an MCP server for every chat and project: saves it in the global
// ~/.config/opencode/opencode.json (`mcp` key), loads it into the running
// engine right away (POST /mcp) and asks Mark to reload the other projects when
// they are idle. It then shows in Mark under Settings > Accounts > MCP servers.
import { tool } from "@opencode-ai/plugin"
import { chmodSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "fs"

const SERVER = "http://127.0.0.1:4096"
const CONFIG = "/root/.config/opencode/opencode.json"
const SECRETS = "/root/.mark/secrets.env"
const KEYS = "/root/.mui/keys"
const RELOAD = "/root/.mui/reload-engine"

/// `{secret:NAME}` -> `{file:/root/.mui/keys/NAME}` (OpenCode file substitution),
/// copying the value from ~/.mark/secrets.env into a 600 key file. The value is
/// never returned.
const resolved = new Map<string, string>()

function resolveSecrets(v: string, missing: Set<string>): string {
  return v.replace(/\{secret:([A-Za-z0-9_]+)\}/g, (_, raw: string) => {
    const name = raw.toUpperCase()
    let value: string | null = null
    try {
      const m = readFileSync(SECRETS, "utf8").match(new RegExp(`^export ${name}='((?:[^']|'\\\\'')*)'$`, "m"))
      if (m) value = m[1].replace(/'\\''/g, "'")
    } catch {}
    if (value == null) {
      missing.add(name)
      return `{file:${KEYS}/${name}}`
    }
    resolved.set(name, value)
    mkdirSync(KEYS, { recursive: true, mode: 0o700 })
    writeFileSync(`${KEYS}/${name}`, value, { mode: 0o600 })
    chmodSync(`${KEYS}/${name}`, 0o600)
    return `{file:${KEYS}/${name}}`
  })
}

function mapValues(o: Record<string, string> | undefined, missing: Set<string>) {
  if (!o) return undefined
  return Object.fromEntries(Object.entries(o).map(([k, v]) => [k, resolveSecrets(String(v), missing)]))
}

export default tool({
  description:
    "Add an MCP server for every chat. Local: type 'local' + `command`. Remote: type 'remote' + `url` (+ `headers`). Keys: request_secret first, then `{secret:ENV_NAME}` in `environment`/`headers` values.",
  args: {
    name: tool.schema.string().describe("Short id, lowercase, e.g. 'notion' or 'github'"),
    type: tool.schema.enum(["local", "remote"]),
    command: tool.schema.array(tool.schema.string()).optional().describe("Local: command and arguments"),
    environment: tool.schema.record(tool.schema.string(), tool.schema.string()).optional().describe("Local: env vars"),
    url: tool.schema.string().optional().describe("Remote: server URL"),
    headers: tool.schema.record(tool.schema.string(), tool.schema.string()).optional().describe("Remote: HTTP headers"),
    enabled: tool.schema.boolean().optional().describe("Default true"),
  },
  async execute(args, context: any) {
    const name = args.name.trim().toLowerCase().replace(/[^a-z0-9_-]+/g, "-")
    if (!name) return JSON.stringify({ added: false, error: "Give the server a name." })
    if (args.type === "local" && !args.command?.length) return JSON.stringify({ added: false, error: "Local servers need `command`." })
    if (args.type === "remote" && !args.url) return JSON.stringify({ added: false, error: "Remote servers need `url`." })
    const missing = new Set<string>()
    const config: Record<string, unknown> =
      args.type === "local"
        ? { type: "local", command: args.command, ...(args.environment ? { environment: mapValues(args.environment, missing) } : {}) }
        : { type: "remote", url: args.url, ...(args.headers ? { headers: mapValues(args.headers, missing) } : {}) }
    config.enabled = args.enabled ?? true

    let cfg: any = { $schema: "https://opencode.ai/config.json" }
    if (existsSync(CONFIG)) {
      try {
        cfg = JSON.parse(readFileSync(CONFIG, "utf8"))
      } catch {
        return JSON.stringify({ added: false, error: `${CONFIG} is not plain JSON (comments?). Fix it first, then retry.` })
      }
    }
    cfg.mcp = { ...(cfg.mcp ?? {}), [name]: config }
    mkdirSync("/root/.config/opencode", { recursive: true })
    writeFileSync(CONFIG, JSON.stringify(cfg, null, 2))

    let status: unknown = null
    let liveError: string | null = null
    try {
      const dir = context?.directory || context?.worktree
      const r = await fetch(`${SERVER}/mcp${dir ? `?directory=${encodeURIComponent(dir)}` : ""}`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        // The live add skips config substitution, so it gets the real values (localhost only, never returned).
        body: JSON.stringify({
          name,
          config: JSON.parse(
            JSON.stringify(config).replace(/\{file:\/root\/\.mui\/keys\/([A-Z0-9_]+)\}/g, (m, n: string) =>
              resolved.has(n) ? JSON.stringify(resolved.get(n)).slice(1, -1) : m,
            ),
          ),
        }),
        signal: AbortSignal.timeout(60000),
      })
      status = r.ok ? await r.json().catch(() => null) : null
      if (!r.ok) liveError = `HTTP ${r.status}: ${(await r.text()).slice(0, 300)}`
    } catch (e) {
      liveError = String(e)
    }
    // Other projects pick it up when Mark reloads the engine (only while idle).
    try {
      writeFileSync(RELOAD, String(Date.now()))
    } catch {}
    return JSON.stringify({
      added: true,
      name,
      saved_in: CONFIG,
      live_status: status,
      live_error: liveError,
      missing_secrets: [...missing],
      note:
        (missing.size
          ? `Missing secrets ${[...missing].join(", ")}: call request_secret for them, then call add_mcp again. `
          : "") +
        "It is listed in Settings > Accounts > MCP servers. Its tools are available now in this chat if live_status " +
        "says connected, otherwise from the next message after Mark reloads.",
    })
  },
})
