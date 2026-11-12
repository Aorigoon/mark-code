---
name: yt-channel
description: >-
  Read a real YouTube channel (the user's or a competitor's) and turn its numbers into a
  report: which videos beat the channel's median, best upload day and hour, title words and
  tags that repeat, and which titles, descriptions and chapters to fix. Use for "analyse my
  channel", "channel SEO", "best time to upload", "compare with these channels", a channel
  link or @handle.
---

# yt-channel

The data tool for the yt-* pack. It only reads public data and never changes the channel.

```bash
python3 ~/.config/opencode/mark-tools/youtube/yt-channel/yt_channel.py <channel link | @handle | video link>
python3 ~/.config/opencode/mark-tools/youtube/yt-channel/yt_channel.py compare @mine @rival1 @rival2   # for yt-viral
```

1. Without `YOUTUBE_API_KEY` it reads the public feed (last 15 videos, no tags, no durations).
   For a real audit, call `request_secret` once for YOUTUBE_API_KEY (free: Google Cloud
   console -> enable "YouTube Data API v3" -> Credentials -> API key). Then it reads up to
   100 uploads with tags, durations, likes and comments.
2. It saves `report.md` and `videos.json` in ~/.config/opencode/mark-tools/youtube/<channel>/.
3. Then use the pack on that data, in this order: `yt-audit` (the ONE fix first), `yt-seo`
   (rewrite the weakest descriptions and tags), `yt-package` (titles; run its title.py),
   `yt-chapters` for long videos with no chapters, `yt-plan` (next videos from the outliers),
   and `yt-viral` on `compare` output.
4. Show the result as one short report in the user's language: the one fix, the best
   day/hour (Pakistan time unless told otherwise), 3 outliers and why, keywords to use, and
   ready-to-paste new title/description/tags for the 3 weakest videos. Never invent a number.
5. Changing titles, descriptions or tags on YouTube itself needs the user's Google login
   (YouTube OAuth). Until that is connected, give paste-ready text; never ask for a password.
