---
name: mark-clean
description: Free storage inside Mark's Linux. Find and delete caches, temp files, old video scratch folders, and (with the user's OK) packages that were installed once and never used again. Use when the user asks to clean up, free space, delete cache, or when a task fails with "No space left on device".
---

# mark-clean

Tool: `python3 ~/.config/opencode/skills/mark-clean/mark_clean.py`

1. `scan` first (add `--days N`, default 7). Tell the user in their language what was found and the total size.
2. `clean` deletes only safe things: apt/pip/npm/bun caches, ~/.cache leftovers, /tmp, `.markvideo` scratch folders older than N days, `__pycache__`. You may run it without asking when the user asked for cleanup.
3. `unused --days 30` lists apt packages whose programs were not run for 30 days, with sizes. NEVER remove a package without asking the user first (ask_user with the list). Then `remove-pkg NAME ...` (apt, pip or npm; runs autoremove).
4. Never delete: the user's projects, finished videos/images, skills, ~/.config/opencode, logins, the OpenCode engine, ffmpeg/python while a video job is running.
5. After a big media job (long video render) run `clean` so scratch files do not pile up.
6. Report what was freed in one short line.
