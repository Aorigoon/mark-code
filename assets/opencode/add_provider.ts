// Mark `add_provider` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Adds a custom OpenAI-compatible provider (Modal, vLLM, LM Studio, Ollama...)
// exactly like Settings > Providers > Add: `provider.<id>` in the global
// ~/.config/opencode/opencode.json with @ai-sdk/openai-compatible, the key in
// ~/.mui/keys/<id> (chmod 600) and only a `{file:...}` reference in the config.
// Everything else in the file is kept. Mark reloads the engine after the turn,
// then the models show in the composer's model picker.
import { tool } from "@opencode-ai/plugin"
import { chmodSync, existsSync, mkdirSync, readFileSync, renameSync, unlinkSync, writeFileSync } from "fs"

const CONFIG = "/root/.config/opencode/opencode.json"
const SECRETS = "/root/.mark/secrets.env"
const KEYS = "/root/.mui/keys"
const RELOAD = "/root/.mui/reload-engine"

function secret(name: string): string | null {
  try {
    const m = readFileSync(SECRETS, "utf8").match(new RegExp(`^export ${name}='((?:[^']|'\\\\'')*)'$`, "m"))
    return m ? m[1].replace(/'\\''/g, "'") : null
  } catch {
    return null
  }
}

export default tool({
  description:
    "Add or update a custom OpenAI-compatible model provider (e.g. a model you deployed on Modal with vLLM). " +
    "It appears in Settings > Providers and its models in the model picker after Mark reloads. " +
    "Key: pass `api_key` as `{secret:ENV_NAME}` (after request_secret, or a key you generated and saved), " +
    "or the literal key you just created; it is stored in a 600 file and never returned. `remove: true` deletes it.",
  args: {
    id: tool.schema.string().describe("lowercase kebab id, e.g. 'modal-qwen'"),
    name: tool.schema.string().optional().describe("Display name, e.g. 'Modal Qwen3-Coder'"),
    base_url: tool.schema.string().optional().describe("OpenAI-compatible base URL ending in /v1"),
    api_key: tool.schema.string().optional().describe("`{secret:ENV_NAME}` or the key; omit if the server has no auth"),
    models: tool.schema
      .array(tool.schema.object({ id: tool.schema.string(), name: tool.schema.string().optional() }))
      .optional()
      .describe("Model IDs as the server lists them at /v1/models"),
    remove: tool.schema.boolean().optional(),
  },
  async execute(args) {
    const id = args.id.trim().toLowerCase()
    if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(id)) return JSON.stringify({ ok: false, error: "id must be lowercase kebab, like modal-qwen" })
    let cfg: any = { $schema: "https://opencode.ai/config.json" }
    if (existsSync(CONFIG)) {
      try {
        const t = readFileSync(CONFIG, "utf8")
        if (t.trim()) cfg = JSON.parse(t)
      } catch {
        return JSON.stringify({ ok: false, error: `${CONFIG} is not plain JSON. Fix it first.` })
      }
    }
    const keyFile = `${KEYS}/${id}`
    const save = () => {
      const text = JSON.stringify(cfg, null, 2)
      JSON.parse(text)
      mkdirSync("/root/.config/opencode", { recursive: true })
      writeFileSync(`${CONFIG}.tmp`, text)
      renameSync(`${CONFIG}.tmp`, CONFIG)
      try {
        writeFileSync(RELOAD, String(Date.now()))
      } catch {}
    }
    if (args.remove) {
      if (cfg.provider) delete cfg.provider[id]
      if (cfg.provider && !Object.keys(cfg.provider).length) delete cfg.provider
      save()
      try {
        unlinkSync(keyFile)
      } catch {}
      return JSON.stringify({ ok: true, removed: id })
    }
    const base = (args.base_url ?? cfg.provider?.[id]?.options?.baseURL ?? "").trim().replace(/\/+$/, "")
    if (!/^https?:\/\//.test(base)) return JSON.stringify({ ok: false, error: "base_url must start with https:// (usually ends with /v1)" })
    const models = args.models ?? []
    if (!models.length && !cfg.provider?.[id]?.models) return JSON.stringify({ ok: false, error: "Give at least one model id." })

    let key: string | null = null
    if (args.api_key) {
      const m = args.api_key.match(/^\{secret:([A-Za-z0-9_]+)\}$/)
      key = m ? secret(m[1].toUpperCase()) : args.api_key.trim()
      if (m && key == null) return JSON.stringify({ ok: false, error: `Secret ${m[1]} is not saved. Call request_secret first.` })
    }
    mkdirSync(KEYS, { recursive: true, mode: 0o700 })
    if (key) writeFileSync(keyFile, key, { mode: 0o600 })
    else if (!existsSync(keyFile)) writeFileSync(keyFile, "none", { mode: 0o600 })
    chmodSync(keyFile, 0o600)

    const old = cfg.provider?.[id] ?? {}
    const oldModels = old.models ?? {}
    cfg.provider = {
      ...(cfg.provider ?? {}),
      [id]: {
        ...old,
        npm: "@ai-sdk/openai-compatible",
        name: args.name?.trim() || old.name || id,
        options: { ...(old.options ?? {}), baseURL: base, apiKey: `{file:${keyFile}}` },
        models: models.length
          ? Object.fromEntries(models.map((m) => [m.id, { ...(oldModels[m.id] ?? {}), name: m.name?.trim() || m.id }]))
          : oldModels,
      },
    }
    save()
    return JSON.stringify({
      ok: true,
      id,
      models: Object.keys(cfg.provider[id].models),
      note: "Saved. Mark reloads the engine after this turn; then pick the model in the composer's model picker. Tell the user.",
    })
  },
})
