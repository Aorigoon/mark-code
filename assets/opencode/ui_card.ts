// Mark generative-UI card tool for OpenCode.
//
// Copied by the Mark app to ~/.config/opencode/tools/ui_card.ts (global custom
// tool location, see https://opencode.ai/docs/custom-tools/). The file name
// makes the tool id `ui_card`.
//
// CONVENTION
// The tool returns a JSON string: {"ui_card": 1, "type": ..., "title": ..., ...}
// The Mark chat renders any completed `ui_card` tool part as an action card.
// Supported `type` values and their extra fields:
//   connect_github      -> runs `gh auth login --web` and shows the device code
//   connect_cloudflare  -> runs `wrangler login` and shows the login URL
//   add_api_key         -> provider: OpenCode provider id (e.g. "anthropic")
//   open_preview        -> url: e.g. "http://127.0.0.1:5173"
//   install_apk         -> path: absolute path inside Linux, e.g. "/root/app/build/app.apk"
//   info                -> just title + description
// The same JSON can also be emitted inline in assistant text as a fenced
// block with the language tag `ui_card`.
import { tool } from "@opencode-ai/plugin"

export default tool({
  description:
    "Show an interactive card with a button in the Mark app UI. Use it when the user must act: " +
    "connect GitHub (connect_github), connect Cloudflare (connect_cloudflare), add a provider API key " +
    "(add_api_key + provider), open a running web app preview (open_preview + url), or install a built " +
    "Android APK (install_apk + path).",
  args: {
    type: tool.schema
      .enum(["connect_github", "connect_cloudflare", "add_api_key", "open_preview", "install_apk", "info"])
      .describe("Card kind"),
    title: tool.schema.string().describe("Short card title"),
    description: tool.schema.string().optional().describe("One or two sentences for the user"),
    url: tool.schema.string().optional().describe("For open_preview: the URL to open"),
    path: tool.schema.string().optional().describe("For install_apk: absolute APK path inside Linux"),
    provider: tool.schema.string().optional().describe("For add_api_key: provider id"),
  },
  async execute(args) {
    return JSON.stringify({ ui_card: 1, ...args })
  },
})
