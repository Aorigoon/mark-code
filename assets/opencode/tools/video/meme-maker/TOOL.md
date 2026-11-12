---
name: meme-maker
description: >-
  Puts memes into the script itself, the way meme-heavy explainer channels
  do: a meme reacting to a line every 30-60 seconds, made by AI
  (look-alike remakes of famous formats, reaction pictures, desi meme-page
  captions). Use when writing any script for a fun, viral or documentary
  video.
---

# meme-maker

Engine: `~/.config/opencode/media/markvideo.py` (meme scenes). Formats list: `python3 ~/.config/opencode/media/markvideo.py memes`.

## How to use memes
1. Write the script first, then mark meme slots: after a surprising number, a bad decision, a twist,
   a "wait, what?" moment. At least one every 60 s, more in fast parts.
2. Each meme reacts to the line just said. Write the line, then the meme:
   - One picture: `{"meme": {"prompt": "office guy staring at an empty wallet", "top": "Salary aate hi EMI:", "format": "caption"}}`
   - Look-alike of a famous format: `{"meme": {"template": "distracted-boyfriend", "top": "Jab salary aati hai"}}`
   - Multi-panel: `{"meme": {"template": "drake-yes-no", "texts": ["Savings", "Naya iPhone EMI pe"]}}`
3. Add punch: `"fx": ["zoom", "boom"]` for reveals, `["sad", "bw"]` for losses, `["deepfry", "shake"]` for chaos.
4. Overlays for quick jokes without a new picture: `"overlays": [{"type": "meme", "text": "BRUH"}]`.

## Humour rules
- Desi, relatable, mildly dark is fine (bankruptcy, taxes, bad decisions, sarcasm about leaders' choices).
- No gaali, no jokes about victims of real tragedies, religion, ethnicity or disability.
- Real people only as real photos (real-photo tool), never AI faces of them.
- Remakes are newly drawn; never paste the original meme photo.
