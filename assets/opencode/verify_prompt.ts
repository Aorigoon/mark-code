// Mark `verify_prompt` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Shows a clean card in the Mark chat for a sign-in step the user finishes on
// their own phone: Google's "tap the number 85 on your phone", "Check your
// phone, tap Yes", or a code sent by SMS / an authenticator app. The user taps
// "Done" (or "Didn't get it") on the card; the answer reaches this tool through
// ~/.mui/bridge, same as request_secret.
import { tool } from "@opencode-ai/plugin"
import { existsSync, readFileSync } from "fs"

const BRIDGE = "/root/.mui/bridge"

/// Same key rule as ChatBridge.slug in the app.
const slug = (s: string) => {
  const t = s.trim().toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "")
  const cut = t.length > 60 ? t.slice(0, 60) : t
  return cut || "task"
}

function answer(key: string, since: number): { status: string } | null {
  const f = `${BRIDGE}/verify_prompt-${key}.json`
  try {
    if (!existsSync(f)) return null
    const j = JSON.parse(readFileSync(f, "utf8"))
    return Number(j.ts ?? 0) >= since - 2000 ? j : null
  } catch {
    return null
  }
}

export default tool({
  description:
    "Show a 2-step verification card when a sign-in waits on the user's phone. kind 'number' = the page shows a number to tap on the phone (Google number match: pass `number`, e.g. '85'); kind 'approve' = 'Check your phone, tap Yes'; kind 'code' = a code arrives by SMS/app (then the user types it into the page with browser handoff). Read the page first and copy the number exactly. Waits for the user's tap.",
  args: {
    kind: tool.schema.enum(["number", "approve", "code"]).describe("What the user does on the phone"),
    number: tool.schema.string().optional().describe("The number shown on the page, exactly (kind number), e.g. '85'"),
    service: tool.schema.string().optional().describe("Service name, e.g. 'Google'"),
    domain: tool.schema.string().optional().describe("Service domain for its logo, e.g. 'google.com'"),
    account: tool.schema.string().optional().describe("The account shown on the page, e.g. 'zain@gmail.com'"),
    device: tool.schema.string().optional().describe("The phone the page names, e.g. 'Galaxy S23'"),
    wait_seconds: tool.schema.number().optional().describe("How long to wait for the tap (default 180)"),
  },
  async execute(args, context) {
    const key = slug(`${args.service ?? args.domain ?? "verify"}-${args.kind}`)
    const started = Date.now()
    const deadline = started + (args.wait_seconds ?? 180) * 1000
    let a: { status: string } | null = null
    while (!a && Date.now() < deadline) {
      await Bun.sleep(1500)
      a = answer(key, started)
    }
    const status = a?.status ?? "timeout"
    return JSON.stringify({
      verify_prompt: 1,
      session: context?.sessionID,
      status,
      note:
        status === "done"
          ? "The user says they approved it on the phone. Read the page (browser read) and continue the sign-in."
          : status === "resend"
            ? "The user did not get the prompt. Read the page; use its 'Resend' or 'Try another way' link, then call verify_prompt again with what the page shows."
            : status === "cancelled"
              ? "The user cancelled the sign-in. Stop the login and ask in one line how they want to continue."
              : "No tap yet. Read the page: if it moved on, continue; otherwise say in one line you are waiting for the phone approval and stop.",
    })
  },
})
