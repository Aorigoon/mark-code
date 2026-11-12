---
name: yt-policy
description: YouTube policy guard for every video Mark makes. Use BEFORE writing a new script (to stay different from past videos), BEFORE upload (pass/fail check), and whenever the user asks about YouTube rules, monetization, AI labels, reused/inauthentic content or copyright.
---
# yt-policy: make every video original and policy-safe

Tool: `python3 ~/.config/opencode/mark-tools/youtube/yt-policy/yt_policy.py` (no args = help). Data in
`~/.config/opencode/mark-tools/youtube/policy/`. It never uploads.

## The flow for every new video (do it in this order)
1. **Research in parallel.** Start these at the same time with the `task` tool (one subagent each),
   then merge what they bring back:
   - Facts: the `wikipedia` tool (search + article) plus web search for anything after the article's
     date. Every number needs a source; keep the source list for the description.
   - Policies: `yt_policy.py policies`. It fetches YouTube's policy pages and says which ones CHANGED
     since last time, with the new lines and dated updates. Read every CHANGED page's saved text and
     apply the new rule to this video. Run it at least once a week.
   - Channel context (when the user has a channel): `yt-channel` report for what works there.
2. **Look at the past.** `yt_policy.py history` and `yt_policy.py plan`. The new video MUST differ from
   the last ones in: hook shape, opening scene order, at least one of caption_style / image_style /
   music feel, chapter angle, meme formats and spacing. No history = first video, any fresh style.
3. **Keep the same** on purpose: the narrator voice, language, humour level and brand colours. A
   consistent narrator is a brand, not a policy problem. Only the template must not repeat.
4. **Write the script** (`yt-script`, `yt-retention`) with a new angle on the topic, then the storyboard.
5. **Memes like a real editor:** only on a real punchline or a reversal in the story, never on a fixed
   timer; gaps uneven (sometimes 40 s, sometimes 3 min); no more than about 1 in 4 scenes; the joke is
   written for THIS moment. Mix formats: caption card, classic, overlay reaction. Make them with AI
   (generic people, animals, objects). Downloaded meme templates (Drake, Grumpy Cat, Success Kid, Pepe,
   TV show stills) are copyrighted photos of real people or characters: do not use them unless the user
   insists and accepts the claim risk; even then never a real person's face from a meme site.
6. **Build** with markvideo (sample first), then **check**:
   `yt_policy.py check spec.json --meta meta.json --video out.mp4`
   Fix every FAIL and re-check. Tell the user the WARNs in one short line each.
7. **Upload** only after a pass (yt-upload refuses public otherwise), then
   `yt_policy.py register spec.json --video-id ID` so the next video knows this one.

## Rules the check enforces (YouTube, Oct 2026)
- Inauthentic content (YPP): no mass-produced, template, near-identical videos. Original script per video.
- Altered/synthetic content: realistic AI scenes need `syntheticMedia: true` (the AI label). Cartoons and
  obvious memes do not.
- No AI images of real people. Real people appear only in licensed real footage.
- Reused content: real footage only from free licences, credits in the description.
- Spam/deceptive: title and thumbnail must match the video; no clickbait promises it does not keep.
- Made for kids must be answered on every upload.
- Misinformation: no false claims on elections, health or violent events; cite sources.
