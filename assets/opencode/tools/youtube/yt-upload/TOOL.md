---
name: yt-upload
description: Upload videos, set thumbnails, update titles/descriptions/tags and set the channel banner on the user's own YouTube channel through the official YouTube Data API. Use when the user asks to upload, publish, schedule or edit a video on YouTube.
---
# yt-upload

Tool: `python3 ~/.config/opencode/mark-tools/youtube/yt-upload/yt_upload.py` (no args = help).

## Connect (once)
1. Needs YOUTUBE_CLIENT_ID and YOUTUBE_CLIENT_SECRET (Settings > Accounts > YouTube). If the tool says
   NEED_CLIENT, call `request_secret` for each, with these steps for the user: console.cloud.google.com >
   new project > enable "YouTube Data API v3" > OAuth consent screen (External, add their Gmail as a
   test user) > Credentials > OAuth client ID > type "TVs and Limited Input devices".
2. `yt_upload.py auth` prints `{"open": url, "code": "ABCD-EFGH"}` and waits (long timeout). Show the
   user the link and the code in one short message: they open it, pick their YouTube channel, allow.
   Then it prints SIGNED_IN and the channel name. The token stays on the phone; never print it.

## Upload
1. Run `yt-policy` check first; fix FAILs.
2. Write meta.json from yt-package / yt-seo output (title <= 70 chars, description with sources and
   _credits.txt, tags, madeForKids false unless it is a kids video, syntheticMedia true when realistic AI
   scenes are in it, language).
3. `yt_upload.py upload video.mp4 meta.json` -> private by default. Use "publishAt" to schedule (pick the
   best hour from the yt-channel report) or "privacy": "public" only when the user says so.
4. `yt_upload.py thumb VIDEO_ID thumb.jpg`, then `yt_policy.py register spec.json --video-id VIDEO_ID`.
5. Send the youtu.be link. Limit: 100 uploads a day per Google project.
Never upload anything the user did not ask for, and never make a video public without their word.
