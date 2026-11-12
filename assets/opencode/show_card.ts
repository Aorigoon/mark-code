// Mark link card tool for OpenCode.
//
// Copied by the Mark app to ~/.config/opencode/tools/show_card.ts, so the
// tool id is `show_card`. It returns {"mark_card": 1, ...args}; the Mark chat
// draws it as one simple link-preview card (picture, title, site). The same
// JSON also works inline in a reply as a fenced block with the tag `card`.
// Usually give just `url`: the app fetches the title, picture and icon.
import { tool } from "@opencode-ai/plugin"

const s = tool.schema

export default tool({
  description:
    "Show a link card in the chat (like a shared-link preview: picture, title, site). Use it on your own when " +
    "you made something the user will open: a GitHub repo you created or pushed, a site you deployed, a page or " +
    "file link. Give just `url`; the app fetches the title, picture and icon itself. Never for status, numbers, " +
    "commands or logs.",
  args: {
    url: s.string().describe("The link the card opens, e.g. https://github.com/user/repo"),
    title: s.string().optional().describe("Only if the page's own title would be wrong"),
    label: s.string().optional().describe("Small word after the site name, e.g. Repo, Live site, Docs"),
    image: s.string().optional().describe("Real https picture URL, only if the page has none"),
  },
  async execute(args) {
    const { label, ...rest } = args
    return JSON.stringify({ mark_card: 1, ...rest, subtitle: label })
  },
})
