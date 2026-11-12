---
name: kaggle-render
description: >-
  Makes the whole video on Kaggle's free GPU instead of the phone: AI
  pictures (SDXL-Lightning), footage, voice, captions and ffmpeg all run
  there, the phone only plans and gets the MP4 back. Much faster for long
  videos. Needs Secret KAGGLE_API_TOKEN.
---

# kaggle-render

Script: `~/.config/opencode/media/markremote.py` (same spec as markvideo).

1. `python3 ~/.config/opencode/media/markremote.py check` -> connected?
   Not connected: tell the user to open Settings > Accounts > Kaggle
   and paste the API token (kaggle.com > Settings > API > Generate New Token; verify the phone
   number on Kaggle so GPU and internet work).
2. Ask the user where to render (ask_user): "Kaggle (fast, free GPU)" or
   "This phone". Remember the answer for the rest of the chat.
3. Sample first: `markremote.py send spec.json --sample`, then
   `markremote.py wait spec.json` (polls every 30 s, downloads the MP4 next
   to the spec, prints JSON with video, cover, credits, dark_percent, ok).
4. Full video: `send spec.json` then `wait spec.json`. Before a long wait set
   wake alarms (wake_alarms) with the estimate. If `wait` returns
   `still_running`, run `wait` again.
5. `ok: false` -> read `error` / `log_tail`, fix the spec, send again.

Rules
- One job at a time per user (Kaggle allows two GPU jobs; keep one free).
- The job turns itself off when done (or after `--hours`, default 4): no
  GPU time is wasted. `--cpu` = no GPU (no AI pictures on Kaggle).
- On Kaggle the voice is always edge (free) in the spec's language.
- Only the spec, files it points to, and Pexels/Pixabay keys are sent.
  Other keys never leave the phone.
- Rough time: a 1-minute video about 10-15 minutes (most of it is start-up),
  a 20-minute video about 45-60 minutes.
