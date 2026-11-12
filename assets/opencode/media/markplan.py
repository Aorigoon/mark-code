#!/usr/bin/env python3
"""markplan: plan a documentary video before building it, then check the plan.

  markplan.py template [minutes]     the plan outline to fill in (markdown)
  markplan.py check spec.json        checks a markvideo spec against the rules:
      - every scene 4-8 s (a new picture at least every ~8 s)
      - a meme at least every 60 s, more in fast parts
      - a good mix: cartoons/AI pictures, maps, real footage/photos, memes, articles
      - no long streaks of the same kind of scene
      - prompts specific enough (who, what, where, when)
      - no AI pictures of real, named people (use "photo" or a stand-in cartoon)
      - a hook in the first scenes, chapters for long videos
  Prints a short report and JSON with "ok" and "fix" (what to change).
"""
import json, re, sys

WPS = 2.6  # spoken words a second (Urdu/Hindi/English narration at +10%)
REAL_PEOPLE = [
    "modi", "imran khan", "shehbaz", "nawaz", "zardari", "bilawal", "maryam nawaz", "asim munir", "trump", "biden",
    "obama", "putin", "zelensky", "xi jinping", "elon musk", "musk", "bezos", "zuckerberg", "mrbeast", "netanyahu",
    "erdogan", "macron", "kim jong", "rahul gandhi", "ambani", "adani", "virat kohli", "babar azam", "shahrukh",
    "salman khan", "amitabh", "nirmala", "warren buffett", "bill gates", "king charles", "rishi sunak", "starmer",
]

TEMPLATE = """# Video plan: <title>

Length: {minutes} min · Language: <ask> · Size: 1920x1080 (or 1080x1920 Short)
Style: one look for the whole video, e.g. "illustrated documentary cartoon, comic style, bold outlines"
Characters (same description in every prompt):
- <Name>: <age, clothes, colours, face, props>

## Hook (0:00-0:30)
- Scene 1: <surprising line> · kind: map | prompt | footage | photo | article | meme
- Scene 2: meme reacting to the hook

## Chapters
1. <chapter title> (~{per} min)
   - Scene: "<narration, 1-2 sentences>" · kind · what the picture shows
   - Meme slot: "<the line it reacts to>" -> meme idea (mild, desi, no gaali)
   - Skit (every 2-3 min): Character A: "..." / Character B: "..."
2. ...

## Proof
- Facts to show with an article card (site, link, words to highlight)
- Maps: which countries to highlight, points, distance lines

## Mix target
~45% cartoons/AI pictures · 15% maps · 15% real footage/photos · 20% memes · 5% article cards
A new picture every 4-8 s, a meme at least every 60 s.

## Ending
- Short recap + subscribe meme
"""


def scene_kind(s):
    for k in ("map", "article", "photo", "footage", "video", "library", "meme"):
        if s.get(k):
            return "meme" if k == "meme" else k
    return "prompt" if s.get("prompt") or s.get("image") else "empty"


def check(spec):
    scenes = []
    if "chapters" in spec:
        for ch in spec["chapters"]:
            scenes += ch.get("scenes", [])
    else:
        scenes = spec.get("scenes", [])
    fix, t, last_meme, streak, prev = [], 0.0, 0.0, 0, None
    kinds = {}
    long_scenes, gaps = [], []
    for i, s in enumerate(scenes, 1):
        words = sum(len(l.get("say", "").split()) for l in s.get("lines", []))
        d = words / WPS
        k = scene_kind(s)
        kinds[k] = kinds.get(k, 0) + d
        if d > 9 and k not in ("map", "article", "footage"):
            long_scenes.append((i, round(d, 1)))
        if d > 14:
            long_scenes.append((i, round(d, 1)))
        if k == "meme" or s.get("overlays"):
            if t - last_meme > 60:
                gaps.append((round(last_meme), round(t)))
            last_meme = t
        streak = streak + 1 if k == prev else 1
        if streak == 5:
            fix.append(f"scenes {i - 4}-{i}: five '{k}' scenes in a row, mix in a map, meme or real photo")
        prev = k
        p = (s.get("prompt") or (s.get("meme") or {}).get("prompt") or "").lower()
        if k == "prompt" and p and len(p.split()) < 7:
            fix.append(f"scene {i}: prompt too short ('{p[:40]}'), say who, what, where, when and the style")
        named = [n for n in REAL_PEOPLE if re.search(r"\b" + re.escape(n) + r"\b", p)]
        if named and k in ("prompt", "meme"):
            fix.append(f"scene {i}: AI picture of a real person ({named[0]}); use \"photo\": \"{named[0].title()}\" "
                       f"or a stand-in cartoon with no real face")
        if k == "empty":
            fix.append(f"scene {i}: nothing to show; add a prompt, map, photo, footage or meme")
        t += d
    if t - last_meme > 60:
        gaps.append((round(last_meme), round(t)))
    for i, d in sorted(set(long_scenes)):
        fix.append(f"scene {i}: about {d} s on one picture; split it so a new picture comes every 4-8 s")
    for a, b in gaps:
        fix.append(f"no meme between {a // 60}:{a % 60:02d} and {b // 60}:{b % 60:02d}; add one that reacts to a line there")
    total = max(t, 1)
    mix = {k: round(v / total * 100) for k, v in sorted(kinds.items(), key=lambda x: -x[1])}
    if t > 240 and mix.get("meme", 0) < 10:
        fix.append(f"memes are {mix.get('meme', 0)}% of the time; aim for 15-25%")
    if t > 240 and mix.get("prompt", 0) > 75:
        fix.append("over 75% AI pictures; add maps, real photos/footage and article cards")
    if t > 600 and "chapters" not in spec:
        fix.append("long video without chapters; split it into 5-7 chapters")
    if scenes and scene_kind(scenes[0]) == "empty" or not spec.get("hook") and t > 60:
        fix.append("add a hook: a surprising first line and \"hook\": {\"text\": ...}")
    return {"ok": not fix, "minutes": round(t / 60, 1), "scenes": len(scenes),
            "seconds_per_scene": round(t / max(1, len(scenes)), 1), "mix_percent": mix, "fix": fix[:25]}


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a:
        print(__doc__); sys.exit(0)
    if a[0] == "template":
        m = int(a[1]) if len(a) > 1 else 20
        print(TEMPLATE.format(minutes=m, per=max(2, m // 6)))
    elif a[0] == "check":
        r = check(json.load(open(a[1])))
        print(f"{r['minutes']} min, {r['scenes']} scenes, {r['seconds_per_scene']} s each, mix {r['mix_percent']}")
        for f in r["fix"]:
            print("- " + f)
        print(json.dumps(r, ensure_ascii=False))
    else:
        print(__doc__)
