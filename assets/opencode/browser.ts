// Mark `browser` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Drives the live browser inside the Mark app, which the user watches in the
// chat with a moving cursor. Talks to the app on http://127.0.0.1:4097.
import { tool } from "@opencode-ai/plugin"

const BASE = "http://127.0.0.1:4097"

export default tool({
  description:
    "Real browser the user watches live. Actions: open(url), read (text + numbered elements), click(index|text), type(index,text,submit?), scroll(dy), back, wait(seconds), type_secret(index, secret env name), capture_secret(secret, index | clipboard:true), handoff(text, seconds): user acts on the page (text = one short line in the user's language), returns on Done (only captcha/payment; a 'tap the number on your phone' screen = verify_prompt tool, a new login = request_secret first). Read after open/click. Cookies persist. Never type passwords with type.",
  args: {
    action: tool.schema.enum(["open", "read", "click", "type", "type_secret", "capture_secret", "scroll", "back", "wait", "handoff"]),
    url: tool.schema.string().optional(),
    index: tool.schema.number().optional().describe("Element number from the last read"),
    text: tool.schema.string().optional().describe("Text to type, visible text of the element to click, or (handoff) what the user should do"),
    secret: tool.schema.string().optional().describe("type_secret / capture_secret: env var name, e.g. GOOGLE_PASSWORD, OPENROUTER_API_KEY"),
    clipboard: tool.schema.boolean().optional().describe("capture_secret: read the key from the clipboard (after clicking Copy)"),
    submit: tool.schema.boolean().optional().describe("Press Enter after typing"),
    dy: tool.schema.number().optional(),
    seconds: tool.schema.number().optional(),
  },
  async execute(args, context?: any) {
    if (args.action === "wait") {
      // (handoff uses seconds too, so only plain waits are capped here)
      await Bun.sleep(Math.min(args.seconds ?? 2, 20) * 1000)
      args = { action: "read" } as any
    }
    try {
      const r = await fetch(`${BASE}/${args.action}`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ ...args, _session: context?.sessionID ?? null }),
        // handoff waits for the user; everything else is quick.
        signal: AbortSignal.timeout(args.action === "handoff" ? (Math.min(args.seconds ?? 600, 1800) + 15) * 1000 : 45000),
      })
      return await r.text()
    } catch (e: any) {
      return JSON.stringify({ ok: false, error: "The Mark browser is not reachable. Is the app open? " + (e?.message ?? "") })
    }
  },
})
