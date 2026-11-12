---
name: real-photo
description: >-
  Real, free photos of real people, places and things from Wikimedia
  Commons (the image Wikipedia uses), with the credit saved. Use whenever a
  video shows a real, named person (presidents, prime ministers, CEOs,
  creators): never ask an image model for a real face.
---

# real-photo

Script: `~/.config/opencode/media/markarticle.py photo`.

## In a video spec
`{"photo": "Shehbaz Sharif", "fx": ["zoom"], "lines": [{"say": "..."}]}`
The photo is downloaded once, credited in the video's _credits.txt, and moves like any picture.

## On its own
`python3 ~/.config/opencode/media/markarticle.py photo "Narendra Modi" out.jpg` (credit in out.jpg.credit)

## Rules
- Only Commons (free licence) photos are used; non-free images are refused.
- Put the credits in the video description.
- Light meme effects (zoom, bw, sad, shake, boom) are fine for reactions. Never face-swap, never put
  words in their mouth, never make it look like they did something they did not.
