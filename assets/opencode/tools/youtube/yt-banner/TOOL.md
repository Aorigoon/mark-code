---
name: yt-banner
description: Make a YouTube channel banner (2560x1440) and profile picture (800x800) with AI characters placed on a canvas, and check ANY banner against YouTube's desktop / tablet / mobile / TV safe areas. Use when the user asks for a banner, channel art, profile picture/logo, or to check how a banner looks on phone and desktop.
---
# yt-banner

Tool: `python3 ~/.config/opencode/mark-tools/youtube/yt-banner/yt_banner.py` (no args = help + spec format).
Needs markvideo setup once (`python3 ~/.config/opencode/media/markvideo.py setup`) for fonts and the
image engine (Cloudflare FLUX when connected, else Pollinations).

## Check a banner the user sends
`yt_banner.py check banner.png` writes `banner_check/zones.jpg` (TV, desktop 2560x423, tablet 1855x423,
mobile safe 1546x423 drawn on it) and `banner_check/devices.jpg` (how each device shows it). Look at both
images yourself, then send both with send_file and say plainly what gets cut (name, text, faces).
If the important part is outside the safe area: `yt_banner.py fit banner.png` shrinks the whole design
into the safe area and checks it again (banner_fixed.png + banner_check_fixed/). Offer a redesign too:
`fit` is a quick fix, a new layout is better.

## Make a new banner + profile picture
1. Ask in one question only what you can't guess: channel name, tagline, and the vibe. Then write
   spec.json (format in the help): background scene with a calm centre, 2-4 characters (generic people,
   animals, mascots: never real people), sides far-left/left/right/far-right, palette, schedule chip.
2. `yt_banner.py both spec.json` -> banner.png, profile.png, previews and the zone check.
3. Look at banner_preview.png / banner_check/devices.jpg and profile_preview.png yourself. Fix and rerun
   (images are cached; delete char_N.png or bg.jpg to redraw only that part).
4. Send banner.png, devices.jpg and profile.png with send_file.
5. Set it: `python3 ~/.config/opencode/mark-tools/youtube/yt-upload/yt_upload.py banner banner.png` when the user
   has connected YouTube and says to apply it. The profile picture cannot be set by the API: tell the
   user to change it in YouTube Studio > Customisation > Branding.

Rules: name and tagline inside the mobile safe area; faces of characters inside the desktop band;
under 6 MB; high contrast text with an outline or a pill behind it.
