// Mark `wake_alarms` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Long jobs (a 30-minute video, big installs) can outlive the app: Android
// may close Mark halfway. Before such a job the agent calls `set` with its
// worst-case estimate; Mark sets Android alarms from now until estimate + 3 h.
// Each alarm wakes THIS chat in the background, but only if the chat is idle
// (the work stopped); a busy chat is left alone. `clear` cancels them all.
import { tool } from "@opencode-ai/plugin"
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "fs"

const BRIDGE = "/root/.mui/bridge"

export default tool({
  description:
    "Safety alarms for long jobs (anything over ~20 min: long video renders, big downloads/installs). action 'set' BEFORE starting: pass your worst-case `estimate_minutes` and `task` (what to finish, self-contained, with file paths). Mark sets Android alarms from now until estimate + 3 h; each one wakes this same chat only if the work has stopped (app closed), so you continue where it stopped. action 'clear' as soon as the job is finished (or cancelled) - always clear.",
  args: {
    action: tool.schema.enum(["set", "clear"]),
    estimate_minutes: tool.schema.number().optional().describe("set: worst-case minutes the job can take on this phone"),
    task: tool.schema.string().optional().describe("set: what to finish, e.g. 'Finish the 29-min video media/emu-war: markvideo.py build spec.json, then check and send it'"),
    every_minutes: tool.schema.number().optional().describe("set: minutes between checks (default 40)"),
  },
  async execute(args, context?: any) {
    const session = context?.sessionID ?? null
    if (!session) return JSON.stringify({ ok: false, error: "No chat id; cannot set alarms." })
    if (args.action === "set" && !(args.estimate_minutes! > 0 && (args.task ?? "").trim())) {
      return JSON.stringify({ ok: false, error: "set needs estimate_minutes and task." })
    }
    const key = `${Date.now()}`
    mkdirSync(BRIDGE, { recursive: true })
    writeFileSync(`${BRIDGE}/wake_alarms-req-${key}.json`, JSON.stringify({
      key, session, action: args.action,
      estimate_minutes: args.estimate_minutes ?? 0,
      every_minutes: args.every_minutes ?? 40,
      task: args.task ?? "",
      directory: context?.directory ?? process.cwd(),
    }))
    const f = `${BRIDGE}/wake_alarms-${key}.json`
    for (let i = 0; i < 40; i++) {
      await Bun.sleep(1000)
      if (existsSync(f)) {
        try { return readFileSync(f, "utf8") } catch {}
      }
    }
    return JSON.stringify({ ok: true, status: "queued", note: "Mark will apply this as soon as the app is active." })
  },
})
