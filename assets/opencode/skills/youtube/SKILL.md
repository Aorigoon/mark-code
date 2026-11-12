---
name: youtube
description: Everything for the user's YouTube channel - scripts, titles, thumbnails, SEO, chapters, Shorts, policy checks, channel reports, banners and uploads. Manages Mark's built-in YouTube tools (Settings > Tools). Use for any YouTube work.
metadata:
  opencode/slash: "true"
---
# YouTube (manager)

You manage Mark's built-in YouTube tools. Each tool is a folder in
`~/.config/opencode/mark-tools/youtube/<tool>/` with a `TOOL.md` (how to use it) and sometimes a
Python script. Pick the right tool(s) for the job, open each one with `mark_tools` action `read`
(or read its TOOL.md), and follow it exactly. Several tools often run in a row.

## Tools
| Tool | Use it for |
|---|---|
| `yt-policy` | Before every new script (stay different from past videos) and before every upload (pass/fail). YouTube rules, monetization, AI labels. |
| `yt-channel` | Report on a real channel (the user's or a rival's): best videos, best upload day/hour, title words, tags. |
| `yt-viral` | What is working in the niche right now, ranked by how far each video beat its own channel. |
| `yt-plan` | A week or month of uploads sized to what the user can really make. |
| `yt-script` | Script from a raw idea: scored hook options, then the full spoken script with retention beats. |
| `yt-package` | Title + thumbnail as one pairing, linted for truncation and vagueness. |
| `yt-seo` | Description, tags, search text (credits from `_credits.txt` at the end). |
| `yt-chapters` | Chapters from a transcript that YouTube will actually render. |
| `yt-shorts` | Shorts hiding inside a long video. |
| `yt-edit` | Edit list from a raw recording's transcript: dead air, fillers, retakes. |
| `yt-retention` | Read a retention export and say where viewers leave and what to change. |
| `yt-comment` | Replies to comments in the creator's voice. |
| `yt-audit` | Whole-channel audit ending in ONE fix. |
| `yt-banner` | Banner 2560x1440 and profile picture with AI characters; checks any banner's safe areas. |
| `yt-upload` | Upload / schedule / edit videos, thumbnails, banner (official API, private by default). |

## Usual flows
- New video: `yt-policy` (plan + research) -> `yt-script` -> make the video in Media mode ->
  `yt-package` + `yt-seo` (+ `yt-chapters` if long) -> `yt-policy check` -> `yt-upload` only when asked.
- Growth question: `yt-channel` (+ `yt-viral`) -> `yt-plan` or `yt-audit`.
- Uploads stay private or scheduled unless the user clearly says public.

## New tools
If a job needs something none of these do (and it will come up again), make a new tool with the
`tool-maker` skill (`mark_tools` action `create`, group `youtube`, skill `youtube`). It appears in
Settings > Tools under "Made by you or AI".

## Added tools
Tools made later for YouTube: run `mark_tools` action `list` with group `youtube` at the start of
YouTube work; anything not in the table above was added later - read it before use.
