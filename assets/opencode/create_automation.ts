// Mark `create_automation` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Shows a card in the Mark chat with the agents as a small graph. When the
// user taps Create, Mark saves the automation (Settings > Automations), sets
// its trigger alarm and, with run_now, starts it right away. Every agent gets
// its own chat where it sets itself up (keys, accounts, tools).
import { tool } from "@opencode-ai/plugin"
import { existsSync, readFileSync } from "fs"

const BRIDGE = "/root/.mui/bridge"

function answer(key: string, since: number): any | null {
  const f = `${BRIDGE}/create_automation-${key}.json`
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
    "Create a multi-agent automation (several agents that work in parallel or one after another and hand results to each other), started by a trigger. Use for pipelines like 'find trends -> make videos -> upload'. For a single prompt on a timer use schedule_task instead. The user confirms on a card. Each agent's instruction must be self-contained; an agent receives the final replies of the agents listed in its `after`.",
  args: {
    name: tool.schema.string().describe("Short title, e.g. 'YouTube Shorts from trends'"),
    automation_id: tool.schema
      .string()
      .optional()
      .describe("Id of an existing automation to fill or change (its Build with AI chat gives it); replaces its trigger and agents"),
    trigger: tool.schema
      .enum(["manual", "once", "daily", "weekly", "monthly", "interval", "app", "webhook", "after"])
      .optional()
      .describe("Default manual. monthly: day of month from `at`'s date. app: every_hours an agent checks `source` for `watch` and the automation runs only when something is new. webhook: anything POSTed to a link Mark makes (a website chat, a form, Zapier) starts a run with the message as input; an agent with deliver ['webhook'] sends its answer back (e.g. a support bot for the user's website). after: starts when the automation named in `source` finishes, with its answer as input"),
    at: tool.schema.string().optional().describe("Phone-local 'HH:MM' or 'YYYY-MM-DD HH:MM' (once/daily/weekly/monthly/interval start)"),
    source: tool.schema.string().optional().describe("For app: the MCP server or connected account name to watch. For after: the other automation's name"),
    watch: tool.schema.string().optional().describe("For app: what counts as new, e.g. 'a new email from my bank'"),
    days: tool.schema
      .array(tool.schema.enum(["mon", "tue", "wed", "thu", "fri", "sat", "sun"]))
      .optional()
      .describe("For weekly"),
    every_hours: tool.schema.number().optional().describe("For interval, 1-168"),
    agents: tool.schema
      .array(
        tool.schema.object({
          name: tool.schema.string().describe("Agent name, e.g. 'Trend finder'"),
          instruction: tool.schema.string().describe("What this agent does on every run"),
          look: tool.schema
            .enum(["bot", "research", "video", "upload", "code", "write", "web", "mail", "data"])
            .optional(),
          after: tool.schema.array(tool.schema.string()).optional().describe("Names of agents whose results it needs; empty = starts on the trigger"),
          role: tool.schema
            .enum(["agent", "manager"])
            .optional()
            .describe("manager: gets EVERY other agent's result (no `after` needed), checks and combines them, and delivers one final answer. Use one manager when several agents work for one result"),
          knowledge: tool.schema
            .string()
            .optional()
            .describe("Website links and notes the agent answers from (it scrapes them into files at setup), e.g. the user's shop and FAQ pages for a support bot"),
          deliver: tool.schema
            .array(tool.schema.enum(["notify", "webhook"]))
            .optional()
            .describe("How the final answer reaches the user: notify = phone notification, webhook = sent back to the webhook trigger's reply link. Usually on the manager or the last agent"),
        }),
      )
      .describe("The agents, in order"),
    run_now: tool.schema.boolean().optional().describe("Start one run right after the user creates it"),
    wait_seconds: tool.schema.number().optional().describe("How long to wait for the user's tap (default 600)"),
  },
  async execute(args) {
    const since = Date.now() - 2000
    if (!args.agents?.length) return JSON.stringify({ created: false, error: "Give at least one agent." })
    const key = slug(args.automation_id ? `${args.name}-${args.automation_id}` : args.name)
    const deadline = Date.now() + (args.wait_seconds ?? 600) * 1000
    while (Date.now() < deadline) {
      const a = answer(key, since)
      if (a) {
        return JSON.stringify(
          a.status === "created"
            ? {
                created: true,
                id: a.id,
                trigger: a.trigger,
                next_run: a.next_run ?? null,
                started: a.started ?? false,
                note: "Created. It is in Settings > Automations; each agent has its own chat where it sets itself up. Tell the user to open it to give the agents what they need.",
              }
            : { created: false, status: a.status, note: "The user tapped Cancel. Do not create it again unless asked." },
        )
      }
      await Bun.sleep(1500)
    }
    return JSON.stringify({
      created: false,
      status: "waiting",
      note: "The user has not confirmed yet. Tell them to tap Create on the card, then continue when they say so.",
    })
  },
})
