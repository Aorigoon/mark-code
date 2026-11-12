// Mark `set_watchdog` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Changes how long Mark's watchdog waits before it stops a silent model or a
// command that prints nothing. Saved in ~/.mui/watchdog.json; the app reads it
// within a few seconds, for every chat, until it is reset.
import { tool } from "@opencode-ai/plugin"
import { existsSync, mkdirSync, readFileSync, unlinkSync, writeFileSync } from "fs"

const FILE = "/root/.mui/watchdog.json"
const DEFAULTS = { model_seconds: 150, command_seconds: 100, long_command_seconds: 600 }
const clamp = (v: number | undefined, lo: number, hi: number) =>
  v == null || !isFinite(v) ? undefined : Math.round(Math.min(hi, Math.max(lo, v)))

export default tool({
  description:
    "Change Mark's watchdog limits when the user asks (e.g. 'give the model more time'). model_seconds: silence " +
    "allowed from the model before it is stopped (default 150). command_seconds: a command printing nothing " +
    "(default 100). long_command_seconds: builds/installs/downloads (default 600). reset: back to defaults. " +
    "Applies to every chat within seconds. Tell the user the new limits.",
  args: {
    model_seconds: tool.schema.number().optional().describe("60 to 3600"),
    command_seconds: tool.schema.number().optional().describe("30 to 3600"),
    long_command_seconds: tool.schema.number().optional().describe("60 to 7200"),
    reset: tool.schema.boolean().optional(),
  },
  async execute(args) {
    if (args.reset) {
      try {
        unlinkSync(FILE)
      } catch {}
      return JSON.stringify({ ok: true, limits: DEFAULTS, note: "Back to the default limits." })
    }
    let cur: any = { ...DEFAULTS }
    if (existsSync(FILE)) {
      try {
        cur = { ...cur, ...JSON.parse(readFileSync(FILE, "utf8")) }
      } catch {}
    }
    const next = {
      model_seconds: clamp(args.model_seconds, 60, 3600) ?? cur.model_seconds,
      command_seconds: clamp(args.command_seconds, 30, 3600) ?? cur.command_seconds,
      long_command_seconds: clamp(args.long_command_seconds, 60, 7200) ?? cur.long_command_seconds,
    }
    mkdirSync("/root/.mui", { recursive: true })
    writeFileSync(FILE, JSON.stringify(next, null, 2))
    return JSON.stringify({ ok: true, limits: next, note: "Saved. Mark applies it to every chat within a few seconds." })
  },
})
