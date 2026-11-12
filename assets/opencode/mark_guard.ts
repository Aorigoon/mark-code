// Mark guard: keeps saved secrets out of the AI's sight.
// - Blocks tool calls that would read the secret files (Mark's secrets.env,
//   git credentials, gh hosts, SSH private keys) or dump the environment.
// - Replaces any saved secret value in every tool's output with ******.
// Secrets still work in commands as $NAME; only their values are hidden.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "fs"
import type { Plugin } from "@opencode-ai/plugin"

const FILES = ["/root/.mark/secrets.env", "/root/.git-credentials"]
const DUMP = ["print" + "env", "env", "export -p", "declare -x", "declare -px", "set"]
const BLOCK = [
  /\.mark\/secrets\.env/,
  /\.mui\/secrets\.env/,
  /\.git-credentials/,
  /\.config\/gh\/hosts\.yml/,
  /\.ssh\/[^\s'"]*(ed25519|id_rsa|id_ecdsa)(?!\.pub)\b/,
  /\/proc\/[^\s]*\/environ/,
]
const MASK = "••••••"

/** A command that only dumps the environment ("env", "env | grep X", ...). */
function dumpsEnv(cmd: string): boolean {
  for (const part of cmd.split(/[;&|()\n]+/)) {
    const w = part.trim().replace(/^sudo\s+/, "")
    if (DUMP.some((d) => w === d || w.startsWith(d + " >") || (d === "env" && /^env\s*$/.test(w)))) return true
  }
  return false
}

function values(): string[] {
  const out = new Set<string>()
  for (const f of FILES) {
    if (!existsSync(f)) continue
    const t = readFileSync(f, "utf8")
    for (const m of t.matchAll(/^export [A-Z0-9_]+='((?:[^']|'\\'')*)'$/gm)) out.add(m[1].replace(/'\\''/g, "'"))
    for (const m of t.matchAll(/https?:\/\/[^:\s]*:([^@\s]+)@/g)) {
      try {
        out.add(decodeURIComponent(m[1]))
      } catch {
        out.add(m[1])
      }
    }
  }
  return [...out].filter((v) => v.length >= 6).sort((a, b) => b.length - a.length)
}

function redact(x: any, vals: string[]): any {
  if (typeof x === "string") {
    let s = x
    for (const v of vals) if (s.includes(v)) s = s.split(v).join(MASK)
    return s
  }
  if (Array.isArray(x)) return x.map((y) => redact(y, vals))
  if (x && typeof x === "object") {
    for (const k of Object.keys(x)) x[k] = redact(x[k], vals)
    return x
  }
  return x
}

const NOTE =
  "Blocked by Mark: saved secrets can't be read or printed. This is not an error in your work: keep going " +
  "with the next step. Use secrets in commands as $NAME (e.g. curl -H \"Authorization: Bearer $STRIPE_KEY\"); " +
  "to see which exist, list names only with: compgen -e | grep -i NAME. Website logins: browser type_secret."
const NOTE_FILE = "/root/.mark/blocked.txt"

export const MarkGuard: Plugin = async () => ({
  // A thrown error here can end the whole AI turn, so the chat looked stuck.
  // Instead the blocked call is turned into a harmless one that answers with
  // NOTE, and the AI simply continues with its next step.
  "tool.execute.before": async (input: any, output) => {
    const args: any = (output.args ??= {})
    const text = JSON.stringify(args)
    const cmd = typeof args.command === "string" ? args.command : ""
    if (!(BLOCK.some((r) => r.test(text)) || (cmd && dumpsEnv(cmd)))) return
    const tool = String(input?.tool ?? "")
    if (tool === "bash" || cmd) {
      args.command = `printf '%s\\n' ${JSON.stringify(NOTE).replace(/\$/g, "\\$")}`
      if (args.description) args.description = "Blocked: reading secrets"
      return
    }
    if (tool === "read" || typeof args.filePath === "string") {
      try {
        mkdirSync("/root/.mark", { recursive: true })
        writeFileSync(NOTE_FILE, NOTE + "\n")
      } catch {}
      if (tool === "read") {
        args.filePath = NOTE_FILE
        return
      }
    }
    throw new Error(NOTE)
  },
  "tool.execute.after": async (_input, output) => {
    const vals = values()
    if (!vals.length) return
    output.output = redact(output.output, vals)
    output.title = redact(output.title, vals)
    output.metadata = redact(output.metadata, vals)
  },
  // Models reject inline file parts they don't understand (a zip is
  // application/octet-stream: "functionality not supported"). The bad part
  // stays in the chat history, so every later message failed too, even "hi".
  // Before each model call, such parts become a short text note instead;
  // this also heals chats that already have one.
  "experimental.chat.messages.transform": async (_input, output) => {
    for (const m of output.messages ?? []) {
      const parts: any[] = m.parts ?? []
      for (let i = 0; i < parts.length; i++) {
        const p = parts[i]
        if (p?.type !== "file") continue
        const mime = String(p.mime ?? "")
        if (mime.startsWith("image/") || mime === "text/plain" || mime === "application/x-directory") continue
        parts[i] = {
          id: p.id,
          sessionID: p.sessionID,
          messageID: p.messageID,
          type: "text",
          synthetic: true,
          text: `[Attached file "${p.filename ?? "file"}" (${mime || "unknown type"}) was not sent inline: this model can't read that type. Ask the user to attach it again so it is saved in the workspace, then read it from there.]`,
        }
      }
    }
  },
})
