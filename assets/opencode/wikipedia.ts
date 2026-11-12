// Mark built-in Wikipedia tool for OpenCode.
//
// Copied by the Mark app to ~/.config/opencode/tools/wikipedia.ts, so the
// tool id is `wikipedia`. Uses Wikipedia's public APIs (no key needed). The
// Mark chat shows each call as "Searching Wikipedia for …" / "Read Wikipedia: …".
import { tool } from "@opencode-ai/plugin"

const s = tool.schema
const UA = "MarkApp/1.42 (https://aorigoon.com; contact@aorigoon.com)"

async function getJson(url: string): Promise<any> {
  const ctl = new AbortController()
  const t = setTimeout(() => ctl.abort(), 20000)
  try {
    const r = await fetch(url, { headers: { "User-Agent": UA, "Api-User-Agent": UA, Accept: "application/json" }, signal: ctl.signal })
    if (r.status === 404) return null
    if (!r.ok) throw new Error(`Wikipedia answered ${r.status}`)
    return await r.json()
  } finally {
    clearTimeout(t)
  }
}

const strip = (h: string) => (h || "").replace(/<[^>]+>/g, "").replace(/&quot;/g, '"').replace(/&amp;/g, "&").replace(/&#039;/g, "'")

export default tool({
  description:
    "Search Wikipedia and read its articles (free, built in, no key). Use it when the user asks to look something " +
    "up on Wikipedia, or for encyclopedic facts: people, places, history, science, definitions. " +
    "action `search` lists matching articles; `summary` gives an article's short intro; `article` gives its full " +
    "plain text (long, use only when the summary is not enough). Use `lang` for other Wikipedias (ur, ar, de…). " +
    "Mention the article title and link in your answer.",
  args: {
    query: s.string().describe("Search words, or the exact article title for summary/article"),
    action: s.enum(["search", "summary", "article"]).optional().describe("Default: search"),
    lang: s.string().optional().describe("Wikipedia language code, default en (ur = Urdu)"),
    limit: s.number().optional().describe("Results for search, 1-10, default 5"),
  },
  async execute(args) {
    const lang = (args.lang || "en").toLowerCase().replace(/[^a-z-]/g, "") || "en"
    const base = `https://${lang}.wikipedia.org`
    const action = args.action || "search"
    const q = args.query.trim()
    if (!q) return "Give a search query or article title."
    const link = (title: string) => `${base}/wiki/${encodeURIComponent(title.replace(/ /g, "_"))}`

    if (action === "search") {
      const n = Math.min(10, Math.max(1, Math.round(args.limit || 5)))
      const j = await getJson(`${base}/w/rest.php/v1/search/page?q=${encodeURIComponent(q)}&limit=${n}`)
      const pages: any[] = j?.pages || []
      if (!pages.length) return `No Wikipedia (${lang}) articles found for "${q}".`
      return pages
        .map((p, i) => `${i + 1}. ${p.title}${p.description ? ` — ${p.description}` : ""}\n   ${strip(p.excerpt)}…\n   ${link(p.title)}`)
        .join("\n")
    }

    if (action === "summary") {
      const j = await getJson(`${base}/api/rest_v1/page/summary/${encodeURIComponent(q.replace(/ /g, "_"))}?redirect=true`)
      if (!j) return `No Wikipedia (${lang}) article titled "${q}". Try action "search" first.`
      return [`# ${j.title}`, j.description ? `_${j.description}_` : "", j.extract || "", j.content_urls?.desktop?.page || link(j.title)]
        .filter(Boolean)
        .join("\n\n")
    }

    const j = await getJson(
      `${base}/w/api.php?action=query&prop=extracts&explaintext=1&redirects=1&format=json&formatversion=2&titles=${encodeURIComponent(q)}`,
    )
    const page = j?.query?.pages?.[0]
    if (!page || page.missing || !page.extract) return `No Wikipedia (${lang}) article titled "${q}". Try action "search" first.`
    const max = 15000
    const text: string = page.extract
    return `# ${page.title}\n${link(page.title)}\n\n${text.length > max ? text.slice(0, max) + "\n\n[…cut, article continues]" : text}`
  },
})
