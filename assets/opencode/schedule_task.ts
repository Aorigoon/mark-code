// Mark `schedule_task` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Shows a small confirmation card in the Mark chat. When the user taps Create,
// Mark adds the task to its Schedule (Settings > Schedule) and sets an Android
// alarm; at that time Mark starts the engine in the background, runs the
// prompt in a new chat and posts a notification, even while the app is closed.
// Mark mirrors every scheduled task to ~/.mui/schedules.json.
import { tool } from "@opencode-ai/plugin"
import { existsSync, readFileSync } from "fs"

const BRIDGE = "/root/.mui/bridge"
const MIRROR = "/root/.mui/schedules.json"
const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

function answer(key: string, since: number): any | null {
  const f = `${BRIDGE}/schedule_task-${key}.json`
  try {
    if (!existsSync(f)) return null
    const j = JSON.parse(readFileSync(f, "utf8"))
    return Number(j.ts ?? 0) >= since ? j : null
  } catch {
    return null
  }
}

function slug(s: string) {
  return s.trim().toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 60) || "task"
}

export default tool({
  description:
    "Schedule a prompt to run later or on repeat; the user confirms on a card, it runs in the background (Settings > Schedule). Times are phone-local (~/.mui/schedules.json has phone_time and existing tasks); `in_minutes` for relative times. `prompt` must be self-contained: the run has no memory of this chat.",
  args: {
    name: tool.schema.string().describe("Short title, e.g. 'Morning news summary'"),
    prompt: tool.schema.string().describe("Full instruction the agent will run at that time"),
    repeat: tool.schema.enum(["once", "daily", "weekly"]).optional().describe("Default once"),
    at: tool.schema
      .string()
      .optional()
      .describe("Phone-local time: 'HH:MM' (next occurrence) or 'YYYY-MM-DD HH:MM' for a one-time date"),
    in_minutes: tool.schema.number().optional().describe("Run once this many minutes from now (instead of `at`)"),
    days: tool.schema
      .array(tool.schema.enum(["mon", "tue", "wed", "thu", "fri", "sat", "sun"]))
      .optional()
      .describe("Weekdays for repeat=weekly, e.g. ['mon','wed','fri']"),
    project_dir: tool.schema
      .string()
      .optional()
      .describe("Run inside this project folder (/root/projects/<name>). Default: this chat's project, if any"),
    wait_seconds: tool.schema.number().optional().describe("How long to wait for the user's tap (default 600)"),
  },
  async execute(args) {
    const since = Date.now() - 2000
    const repeat = args.repeat ?? "once"
    const at = (args.at ?? "").trim()
    if (args.in_minutes == null && !/^(\d{4}-\d{2}-\d{2}[ T])?\d{1,2}:\d{2}$/.test(at)) {
      return JSON.stringify({ created: false, error: "Pass `at` as 'HH:MM' or 'YYYY-MM-DD HH:MM', or `in_minutes`." })
    }
    if (args.in_minutes != null && (repeat !== "once" || args.in_minutes < 1)) {
      return JSON.stringify({ created: false, error: "`in_minutes` (>= 1) only works with repeat 'once'." })
    }
    if (repeat === "weekly" && !(args.days ?? []).some((d) => DAYS.includes(d))) {
      return JSON.stringify({ created: false, error: "repeat 'weekly' needs `days`." })
    }
    const key = slug(args.name)
    const deadline = Date.now() + (args.wait_seconds ?? 600) * 1000
    while (Date.now() < deadline) {
      const a = answer(key, since)
      if (a) {
        return JSON.stringify(
          a.status === "created"
            ? {
                created: true,
                id: a.id,
                schedule: a.schedule,
                next_run: a.next_run ?? null,
                note: "Scheduled. It shows in Settings > Schedule, where the user can edit, pause or run it now.",
              }
            : {
                created: false,
                status: a.status,
                detail: a.detail ?? null,
                note: a.status === "cancelled" ? "The user tapped Cancel. Do not schedule it again unless asked." : "Scheduling failed.",
              },
        )
      }
      await Bun.sleep(1500)
    }
    let existing: string[] = []
    try {
      existing = JSON.parse(readFileSync(MIRROR, "utf8")).tasks.map((t: any) => t.title)
    } catch {}
    return JSON.stringify({
      created: false,
      status: "waiting",
      existing_tasks: existing,
      note: "The user has not confirmed yet. Tell them to tap Create on the card, then continue when they say so.",
    })
  },
})
