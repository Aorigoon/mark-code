// Mark `request_secret` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Shows a secure Secret box in the Mark chat. The user types the value there;
// Mark stores it encrypted and exports it in ~/.mark/secrets.env. This tool only
// waits until the variable exists. It never reads or returns the value.
import { tool } from "@opencode-ai/plugin"
import { existsSync, readFileSync } from "fs"

const FILE = "/root/.mark/secrets.env"
const BRIDGE = "/root/.mui/bridge"

/// Same key rule as ChatBridge.slug in the app.
const slug = (s: string) => {
  const t = s.trim().toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "")
  const cut = t.length > 60 ? t.slice(0, 60) : t
  return cut || "task"
}

/// The card writes ~/.mui/bridge/request_secret-<key>.json when the user closes
/// it ("declined") or logs in themselves in the Mark browser ("browser_login").
function answer(key: string, since: number): { status: string; url?: string } | null {
  const f = `${BRIDGE}/request_secret-${key}.json`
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
    "Ask the user for an API key, token or password in a secure box (stored encrypted, exported as env vars; you never see it). Never ask for secrets in chat. Related values go in one box with `fields`. Pass `app` + `domain` for a new service (adds it to Accounts) or a website login (email/username AND password fields; then browser type_secret). Result browser_login = user logged in themselves.",
  args: {
    name: tool.schema.string().describe("Environment variable name, e.g. STRIPE_SECRET_KEY (the first one when using fields)"),
    fields: tool.schema
      .array(
        tool.schema.object({
          name: tool.schema.string().describe("Environment variable name"),
          label: tool.schema.string().optional().describe("Field title, e.g. 'Token ID'"),
          hint: tool.schema.string().optional().describe("Placeholder, e.g. 'ak-...'"),
        }),
      )
      .optional()
      .describe("Two or more inputs shown in one box. Use when values belong together."),
    label: tool.schema.string().optional().describe("Short title shown in the box, e.g. 'Stripe secret key'"),
    help: tool.schema.string().optional().describe("One line on where the user finds it"),
    app: tool.schema
      .string()
      .optional()
      .describe("Service display name, e.g. 'YouTube'. When set, saving the key adds this app to Mark's Accounts page"),
    domain: tool.schema
      .string()
      .optional()
      .describe("The service's website domain for its logo, e.g. 'youtube.com' (no https://)"),
    wait_seconds: tool.schema.number().optional().describe("How long to wait for the user (default 900)"),
  },
  async execute(args) {
    const norm = (n: string) => n.toUpperCase().replace(/[^A-Z0-9_]/g, "_")
    const names = args.fields?.length ? args.fields.map((f) => norm(f.name)) : [norm(args.name)]
    // A website login must ask for the email/username too, not only the password.
    const isLogin = names.some((n) => n.includes("PASSWORD") || n.endsWith("_PASS"))
    const hasUser = names.some((n) => /EMAIL|USER|LOGIN|PHONE/.test(n))
    if (isLogin && !hasUser) {
      return JSON.stringify({
        saved: false,
        error:
          "A login needs both values in one card. Call request_secret again with fields for the email/username " +
          "(e.g. GOOGLE_EMAIL) AND the password (e.g. GOOGLE_PASSWORD), plus app and domain.",
      })
    }
    const name = names.join(", ")
    const has = () => {
      if (!existsSync(FILE)) return false
      const t = readFileSync(FILE, "utf8")
      return names.every((n) => t.includes(`export ${n}=`) || t.includes(`# browser-only ${n}\n`))
    }
    const key = slug(names.join("-"))
    const started = Date.now()
    let ok = has()
    let a: { status: string; url?: string } | null = null
    const deadline = Date.now() + (args.wait_seconds ?? 900) * 1000
    while (!ok && !a && Date.now() < deadline) {
      await Bun.sleep(1500)
      ok = has()
      a = answer(key, started)
    }
    if (!ok && a?.status === "browser_login") {
      return JSON.stringify({
        name,
        saved: false,
        status: "browser_login",
        url: a.url,
        note: "The user logged in themselves in the Mark browser instead of sharing the secret. Continue with the browser tool (read the page first); the session is saved there.",
      })
    }
    if (!ok && a?.status === "declined_final") {
      return JSON.stringify({
        name,
        saved: false,
        status: "declined_final",
        note: "The user said no to this box again (twice or more in this chat). Do NOT call request_secret for it again in this chat and do not open a browser handoff for it. Continue without it, or say in one line what you cannot do without it and stop.",
      })
    }
    if (!ok && a?.status === "declined") {
      return JSON.stringify({
        name,
        saved: false,
        status: "declined",
        note: "The user closed the box and did not share it. Do not ask again right away and do not open the browser by yourself. In one line, offer to continue without it or to let them log in themselves in the browser (only open browser handoff if they say yes).",
      })
    }
    return JSON.stringify({
      name,
      saved: ok,
      ...(args.app ? { app: args.app, account: ok ? "Added to Accounts" : "Added to Accounts once saved" } : {}),
      note: ok
        ? (readFileSync(FILE, "utf8").includes(`# browser-only ${names[0]}\n`)
            ? `Saved as a website login: type it with browser type_secret (${names.join(", ")}). It is browser-only, not in shell commands.`
            : `Available as ${names.map((n) => "$" + n).join(", ")} in shell commands. The value is hidden from you (output shows ••••••); never try to print or read it.`)
        : "The user has not filled the box yet. Say in one line that you are waiting for it and stop; when they save it, Mark sends you a message and you continue.",
    })
  },
})
