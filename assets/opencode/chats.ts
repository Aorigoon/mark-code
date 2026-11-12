// Mark `chats` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Lets the AI see the user's OTHER chats: home chats, every project's chats,
// schedule and safety-alarm chats. A scheduled run can check what a project
// chat already built (and the other way round) so work is shared, not redone.
// Read-only: it never writes into another chat.
import { tool } from "@opencode-ai/plugin"
import { existsSync, readFileSync, readdirSync, statSync } from "fs"

const BASE = "http://127.0.0.1:4096"
const HOME = "/root"
const PROJECTS = "/root/projects"

function places(): { name: string; dir: string }[] {
  const out = [{ name: "Home chats", dir: HOME }]
  try {
    if (existsSync(PROJECTS)) {
      for (const n of readdirSync(PROJECTS)) {
        const d = `${PROJECTS}/${n}`
        try { if (statSync(d).isDirectory() && !n.startsWith(".")) out.push({ name: n, dir: d }) } catch {}
      }
    }
  } catch {}
  return out
}

async function get(path: string, dir: string): Promise<any> {
  const sep = path.includes("?") ? "&" : "?"
  const r = await fetch(`${BASE}${path}${sep}directory=${encodeURIComponent(dir)}`)
  if (!r.ok) throw new Error(`HTTP ${r.status}`)
  return r.json()
}

// Schedule chats, from Mark's mirror of Settings > Scheduled tasks.
function scheduleChats(): Map<string, string> {
  const m = new Map<string, string>()
  try {
    const j = JSON.parse(readFileSync("/root/.mui/schedules.json", "utf8"))
    for (const t of j.tasks ?? []) {
      const label = String(t.id ?? "").startsWith("wake-") ? `safety alarm` : `schedule: ${t.title ?? t.id}`
      for (const id of t.session_ids ?? []) if (!m.has(id) || label.startsWith("schedule")) m.set(id, label)
    }
  } catch {}
  return m
}

async function allSessions(placeFilter?: string) {
  const rows: any[] = []
  const sched = scheduleChats()
  for (const p of places()) {
    if (placeFilter && !p.name.toLowerCase().includes(placeFilter.toLowerCase())) continue
    try {
      const list = await get("/session", p.dir)
      for (const s of Array.isArray(list) ? list : []) {
        if (s.parentID) continue // sub agents
        if (s.directory && s.directory !== p.dir) continue
        rows.push({
          id: s.id,
          title: s.title ?? "",
          place: p.name,
          directory: p.dir,
          updated: new Date(s.time?.updated ?? s.time?.created ?? 0).toISOString(),
          _t: s.time?.updated ?? s.time?.created ?? 0,
          ...(sched.has(s.id) ? { kind: sched.get(s.id) } : {}),
        })
      }
    } catch {}
  }
  rows.sort((a, b) => b._t - a._t)
  return rows
}

function partsText(entry: any, full: boolean): string {
  const out: string[] = []
  for (const p of entry.parts ?? []) {
    if (p.type === "text" && p.text && !p.synthetic) out.push(p.text)
    else if (p.type === "tool") {
      const st = p.state ?? {}
      const title = st.title || st.input?.description || st.input?.filePath || st.input?.command || ""
      out.push(`[tool ${p.tool}${title ? `: ${String(title).slice(0, 120)}` : ""} - ${st.status ?? ""}]`)
      if (full && st.status === "completed" && typeof st.output === "string") out.push(st.output.slice(0, 600))
    }
  }
  return out.join("\n")
}

export default tool({
  description:
    "See the user's other chats (home chats, every project's chats, schedule and safety-alarm chats). Read-only. Use it to share work between chats: a scheduled run checks what a project chat already built before continuing, a project chat checks what a schedule did, nothing is redone. action 'list' = recent chats (optional `place` = project name or 'Home', `query` filters titles); 'read' = the last messages of one chat (`id`, from list); 'search' = find words across recent chats' messages. Never paste another chat's private details to the user unless relevant to the task.",
  args: {
    action: tool.schema.enum(["list", "read", "search"]),
    id: tool.schema.string().optional().describe("read: chat id from list"),
    place: tool.schema.string().optional().describe("list/search: project name, or 'Home'"),
    query: tool.schema.string().optional().describe("list: words in the title; search: words in the messages"),
    limit: tool.schema.number().optional().describe("list: max chats (default 30); read: last N messages (default 12); search: chats to scan (default 15)"),
    full: tool.schema.boolean().optional().describe("read: include short tool outputs"),
  },
  async execute(args, context?: any) {
    const me = context?.sessionID ?? ""
    try {
      if (args.action === "list") {
        let rows = await allSessions(args.place)
        const q = (args.query ?? "").toLowerCase().trim()
        if (q) rows = rows.filter((r) => r.title.toLowerCase().includes(q))
        rows = rows.slice(0, Math.max(1, args.limit ?? 30)).map(({ _t, ...r }) => ({ ...r, ...(r.id === me ? { this_chat: true } : {}) }))
        return JSON.stringify({ ok: true, places: places().map((p) => p.name), chats: rows })
      }
      if (args.action === "read") {
        if (!args.id) return JSON.stringify({ ok: false, error: "read needs id (use list first)." })
        const rows = await allSessions()
        const s = rows.find((r) => r.id === args.id)
        if (!s) return JSON.stringify({ ok: false, error: "Chat not found." })
        const msgs = await get(`/session/${s.id}/message`, s.directory)
        const n = Math.max(1, args.limit ?? 12)
        const last = (Array.isArray(msgs) ? msgs : []).slice(-n).map((m: any) => ({
          role: m.info?.role,
          time: new Date(m.info?.time?.created ?? 0).toISOString(),
          text: partsText(m, !!args.full).slice(0, 4000),
        })).filter((m: any) => m.text.trim())
        return JSON.stringify({ ok: true, chat: { id: s.id, title: s.title, place: s.place, directory: s.directory, updated: s.updated }, messages: last })
      }
      // search
      const q = (args.query ?? "").toLowerCase().trim()
      if (!q) return JSON.stringify({ ok: false, error: "search needs query." })
      const words = q.split(/\s+/).filter(Boolean)
      const rows = (await allSessions(args.place)).filter((r) => r.id !== me).slice(0, Math.max(1, args.limit ?? 15))
      const hits: any[] = []
      for (const s of rows) {
        try {
          const msgs = await get(`/session/${s.id}/message`, s.directory)
          for (const m of Array.isArray(msgs) ? msgs : []) {
            const t = partsText(m, false)
            const low = t.toLowerCase()
            if (words.every((w) => low.includes(w))) {
              const i = low.indexOf(words[0])
              hits.push({ id: s.id, title: s.title, place: s.place, role: m.info?.role, snippet: t.slice(Math.max(0, i - 150), i + 350) })
              if (hits.length >= 20) break
            }
          }
        } catch {}
        if (hits.length >= 20) break
      }
      return JSON.stringify({ ok: true, hits })
    } catch (e: any) {
      return JSON.stringify({ ok: false, error: String(e?.message ?? e) })
    }
  },
})
