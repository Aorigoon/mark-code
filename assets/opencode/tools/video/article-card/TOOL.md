---
name: article-card
description: >-
  Proof cards for documentaries: reads a news or Wikipedia page, takes a
  real screenshot, and animates a clean article card over it with a yellow
  marker sweeping across the exact words you quote, plus the source name
  and link. Use whenever the script states a fact a viewer might doubt
  ("BBC reported...", "according to Wikipedia...").
---

# article-card

Script: `~/.config/opencode/media/markarticle.py`.

## In a video spec
```json
{"article": {"url": "https://www.bbc.com/news/...", "highlight": "exact words from the article"},
 "lines": [{"say": "BBC ne bhi yahi likha..."}]}
```
The source link goes into the video's credits file automatically.

## On its own
- `python3 ~/.config/opencode/media/markarticle.py article URL out.mp4 --highlight "words" --seconds 6`
- out.png for a still; out.mp4.json has the title, site, date and the quoted paragraph.

## Rules
- Quote one or two sentences only (fair use); never read a whole article on screen.
- `highlight` must be words that really appear in the article (open the page first and copy them).
- Prefer free-to-read sources: Wikipedia, BBC, Reuters, AP, Al Jazeera, Dawn, government sites.
- If the screenshot is not ready the card still works on a plain background.
