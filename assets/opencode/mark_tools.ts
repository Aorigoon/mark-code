// Mark `mark_tools` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Tools are reusable work steps: ~/.config/opencode/mark-tools/<group>/<name>/TOOL.md
// (+ scripts). Built-in ones (the YouTube pack) are listed in .builtin.json and
// are read-only; the AI makes new ones with `create` (Settings > Tools shows
// them under "Made by you or AI"). Skills manage tools: a tool can name its skill.
import { tool } from "@opencode-ai/plugin"
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync, chmodSync, appendFileSync } from "fs"

const HOME = process.env.HOME || "/root"
const ROOT = `${HOME}/.config/opencode/mark-tools`
const SKILLS = `${HOME}/.config/opencode/skills`

function builtin(): Set<string> {
  try {
    const j = JSON.parse(readFileSync(`${ROOT}/.builtin.json`, "utf8"))
    return new Set(Object.values(j).flat() as string[])
  } catch {
    return new Set()
  }
}

// Top-level `key: value` front matter, plus folded `key: >-` blocks.
function front(text: string): Record<string, string> {
  const m = text.match(/^---\s*\n([\s\S]*?)\n---/)
  const out: Record<string, string> = {}
  if (!m) return out
  let key = ""
  for (const line of m[1].split("\n")) {
    const kv = line.match(/^([A-Za-z_][\w-]*):\s*(.*)$/)
    if (kv) {
      key = kv[1]
      const v = kv[2].trim()
      out[key] = v === ">-" || v === ">" || v === "|" ? "" : v.replace(/^["']|["']$/g, "")
    } else if (key && /^\s+/.test(line)) {
      out[key] = `${out[key]} ${line.trim()}`.trim()
    }
  }
  return out
}

type Row = { name: string; group: string; description: string; built_in: boolean; skill?: string; made_by?: string; path: string; files: string[] }

function all(): Row[] {
  const b = builtin()
  const rows: Row[] = []
  if (!existsSync(ROOT)) return rows
  for (const g of readdirSync(ROOT)) {
    const gd = `${ROOT}/${g}`
    if (g.startsWith(".") || !statSync(gd).isDirectory()) continue
    for (const n of readdirSync(gd)) {
      const td = `${gd}/${n}`
      const f = `${td}/TOOL.md`
      if (!existsSync(f)) continue
      const fm = front(readFileSync(f, "utf8"))
      rows.push({
        name: fm.name || n,
        group: g,
        description: fm.description || "",
        built_in: b.has(n),
        ...(fm.skill ? { skill: fm.skill } : {}),
        ...(fm.made_by ? { made_by: fm.made_by } : {}),
        path: td,
        files: readdirSync(td).filter((x) => x !== "TOOL.md" && !x.startsWith(".") && x !== "__pycache__"),
      })
    }
  }
  rows.sort((a, c) => a.group.localeCompare(c.group) || a.name.localeCompare(c.name))
  return rows
}

const kebab = (s: string) => s.trim().toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "")
const yaml = (s: string) => {
  const one = s.replace(/\n/g, " ").trim()
  return /[:#"']/.test(one) ? `"${one.replace(/"/g, '\\"')}"` : one
}

export default tool({
  description:
    "Mark's reusable tools (Settings > Tools): each is ~/.config/opencode/mark-tools/<group>/<name>/TOOL.md plus scripts. 'list' = all tools (optional `group`); 'read' = a tool's TOOL.md and files (follow it exactly); 'create' = save a NEW tool so it can be used again next time (load the tool-maker skill first; test the script before saving); 'delete' = remove a tool made by the user or AI (built-ins are read-only). Skills manage tools: pass `skill` to link a new tool to the skill that uses it.",
  args: {
    action: tool.schema.enum(["list", "read", "create", "delete"]),
    name: tool.schema.string().optional().describe("read/create/delete: tool name (kebab-case)"),
    group: tool.schema.string().optional().describe("list: filter; create: family folder, e.g. youtube, pdf (default my-tools)"),
    description: tool.schema.string().optional().describe("create: one line - what it does and when to use it"),
    instructions: tool.schema.string().optional().describe("create: TOOL.md body - usage, inputs, outputs, examples"),
    files: tool.schema.record(tool.schema.string(), tool.schema.string()).optional().describe("create: extra files { 'script.py': '<code>' } written next to TOOL.md"),
    skill: tool.schema.string().optional().describe("create: the skill that manages this tool"),
    made_by: tool.schema.enum(["ai", "user"]).optional().describe("create: 'user' when the user wrote/dictated it (default ai)"),
  },
  async execute(args) {
    try {
      if (args.action === "list") {
        let rows = all()
        if (args.group) rows = rows.filter((r) => r.group === kebab(args.group!))
        return JSON.stringify({ ok: true, root: ROOT, tools: rows.map(({ path, files, ...r }) => r) })
      }
      const name = kebab(args.name ?? "")
      if (!name) return JSON.stringify({ ok: false, error: "name is required." })
      const found = all().find((r) => r.name === name || r.path.endsWith(`/${name}`))
      if (args.action === "read") {
        if (!found) return JSON.stringify({ ok: false, error: `No tool "${name}". Use list.` })
        return JSON.stringify({ ok: true, ...found, tool_md: readFileSync(`${found.path}/TOOL.md`, "utf8") })
      }
      if (args.action === "delete") {
        if (!found) return JSON.stringify({ ok: false, error: `No tool "${name}".` })
        if (found.built_in) return JSON.stringify({ ok: false, error: "Built-in tools can't be deleted." })
        rmSync(found.path, { recursive: true, force: true })
        return JSON.stringify({ ok: true, deleted: name })
      }
      // create
      if (builtin().has(name)) return JSON.stringify({ ok: false, error: "That is a built-in tool's name; pick another." })
      if (!(args.description ?? "").trim() || !(args.instructions ?? "").trim()) {
        return JSON.stringify({ ok: false, error: "create needs description and instructions." })
      }
      const group = kebab(args.group ?? "") || "my-tools"
      const dir = found && !found.built_in ? found.path : `${ROOT}/${group}/${name}`
      mkdirSync(dir, { recursive: true })
      const skill = args.skill ? kebab(args.skill) : ""
      writeFileSync(
        `${dir}/TOOL.md`,
        `---\nname: ${name}\ndescription: ${yaml(args.description!)}\nmade_by: ${args.made_by ?? "ai"}\n${skill ? `skill: ${skill}\n` : ""}created: ${new Date().toISOString().slice(0, 10)}\n---\n# ${name}\n\n${args.instructions!.trim()}\n`,
      )
      const written: string[] = []
      for (const [fname, content] of Object.entries(args.files ?? {})) {
        const safe = fname.replace(/\.\.+/g, "").replace(/^\/+/, "")
        if (!safe || safe === "TOOL.md") continue
        const p = `${dir}/${safe}`
        mkdirSync(p.substring(0, p.lastIndexOf("/")), { recursive: true })
        writeFileSync(p, content)
        if (/\.(py|sh)$/.test(safe)) try { chmodSync(p, 0o755) } catch {}
        written.push(p)
      }
      // A user/AI skill gets the tool listed so it is found next time
      // (built-in skills are rewritten by the app; they use `list` instead).
      let linked = false
      const sk = `${SKILLS}/${skill}/SKILL.md`
      if (skill && existsSync(sk)) {
        const text = readFileSync(sk, "utf8")
        if (!text.includes(`\`${name}\``) && !text.includes("mark_tools` action `list` with group")) {
          appendFileSync(sk, `${text.includes("## Tools (mark_tools)") ? "" : "\n\n## Tools (mark_tools)\nRead each with `mark_tools` action `read` before use.\n"}- \`${name}\`: ${args.description!.trim()}\n`)
          linked = true
        }
      }
      return JSON.stringify({ ok: true, tool: name, group, path: dir, files: written, linked_to_skill: linked ? skill : null, note: "Saved. It shows in Settings > Tools. Run it once from its path to prove it works." })
    } catch (e: any) {
      return JSON.stringify({ ok: false, error: String(e?.message ?? e) })
    }
  },
})
