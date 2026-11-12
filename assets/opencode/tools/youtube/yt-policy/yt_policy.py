#!/usr/bin/env python3
"""Mark YouTube policy checker (stdlib only, runs on the phone).

  yt_policy.py policies              fetch YouTube's policy pages, say which changed since last time
  yt_policy.py history               fingerprints of past videos (style, structure, memes, voice)
  yt_policy.py plan                  what the NEXT video must do differently (from history)
  yt_policy.py check spec.json [--meta meta.json] [--video out.mp4]
                                     pass/fail report before upload; writes policy/last_check.json
  yt_policy.py register spec.json [--video-id ID] [--title "..."]
                                     add a finished video to the history

Data lives in ~/.config/opencode/mark-tools/youtube/policy/. It never uploads anything.
"""
import difflib, hashlib, html, json, os, re, statistics, sys, time, urllib.request

HOME = os.path.expanduser("~/.config/opencode/mark-tools/youtube/policy")
LIB = os.path.join(HOME, "library.json")
UA = "MarkApp/1.42 (https://github.com/Aorigoon/mark-app; policy check)"

POLICY_PAGES = {
    "monetization (YPP, inauthentic & reused content)": "https://support.google.com/youtube/answer/1311392?hl=en",
    "AI / altered or synthetic content disclosure": "https://support.google.com/youtube/answer/14328491?hl=en",
    "spam, deceptive practices & scams": "https://support.google.com/youtube/answer/2801973?hl=en",
    "community guidelines": "https://support.google.com/youtube/answer/9288567?hl=en",
    "misinformation": "https://support.google.com/youtube/answer/10834785?hl=en",
    "thumbnails": "https://support.google.com/youtube/answer/9229980?hl=en",
    "advertiser-friendly guidelines": "https://support.google.com/youtube/answer/6162278?hl=en",
    "copyright & fair use": "https://support.google.com/youtube/answer/9783148?hl=en",
    "made for kids": "https://support.google.com/youtube/answer/9528076?hl=en",
    "API developer policies": "https://developers.google.com/youtube/terms/developer-policies",
}

# Real people must never be AI-drawn (only real licensed footage). Extend as needed.
REAL_PEOPLE = ["putin", "trump", "biden", "modi", "imran khan", "nawaz", "shehbaz", "maryam nawaz", "bilawal",
               "zardari", "asim munir", "musk", "elon", "xi jinping", "zelensky", "netanyahu", "erdogan", "mbs",
               "obama", "kamala", "rahul gandhi", "kejriwal", "yogi", "shah rukh", "salman khan", "virat", "babar azam",
               "zuckerberg", "bezos", "ambani", "adani", "taylor swift", "ronaldo", "messi", "macron", "sunak",
               "starmer", "khamenei", "kim jong"]
CLICKBAIT = ["shocking", "you won't believe", "100% real", "gone wrong", "must watch", "exposed!!!", "not clickbait",
             "free money", "guaranteed", "giveaway", "breaking!!!"]


def _load():
    return json.load(open(LIB, encoding="utf-8")) if os.path.exists(LIB) else []


def _save(lib):
    os.makedirs(HOME, exist_ok=True)
    json.dump(lib, open(LIB, "w", encoding="utf-8"), ensure_ascii=False, indent=1)


def _scenes(spec):
    if spec.get("chapters"):
        out = []
        for ch in spec["chapters"]:
            out += ch.get("scenes", [])
        return out
    return spec.get("scenes", [])


def _kind(s):
    if s.get("meme"): return "M"
    if s.get("footage"): return "F"
    if s.get("video"): return "V"
    if s.get("image"): return "I"
    return "P"


def fingerprint(spec):
    sc = _scenes(spec)
    words, meme_at, n = [], [], 0
    for s in sc:
        if s.get("meme") or any(o.get("type") == "meme" for o in s.get("overlays", [])):
            meme_at.append(n)
        for l in s.get("lines", []):
            w = re.findall(r"\w+", (l.get("say") or "").lower())
            words += w; n += len(w)
    hook = (spec.get("hook") or {}).get("text", "")
    return {
        "title": spec.get("title", ""), "at": time.strftime("%Y-%m-%d"),
        "structure": "".join(_kind(s) for s in sc),
        "chapters": [c.get("title", "") for c in spec.get("chapters", [])],
        "style": {k: spec.get(k) for k in ("caption_style", "image_style", "voice", "tts", "size", "rate")},
        "hook": hook, "hook_shape": _hook_shape(hook),
        "meme_at_words": meme_at, "words": n, "minutes": round(n / 150, 1),
        "meme_formats": sorted({(s.get("meme") or {}).get("format", "caption") for s in sc if s.get("meme")}),
        "shingles": sorted(_shingles(words))[:4000],
    }


def _hook_shape(h):
    h = h.strip()
    if not h: return "none"
    if "?" in h: return "question"
    if re.search(r"\d", h): return "number"
    if h.isupper(): return "caps-statement"
    return "statement"


def _shingles(words, k=5):
    return {hashlib.md5(" ".join(words[i:i + k]).encode()).hexdigest()[:10] for i in range(max(0, len(words) - k + 1))}


def _jacc(a, b):
    a, b = set(a), set(b)
    return len(a & b) / max(1, len(a | b))


def cmd_policies():
    os.makedirs(os.path.join(HOME, "pages"), exist_ok=True)
    seen = json.load(open(os.path.join(HOME, "pages.json"))) if os.path.exists(os.path.join(HOME, "pages.json")) else {}
    out = []
    for name, url in POLICY_PAGES.items():
        try:
            raw = urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA}), timeout=40).read().decode("utf-8", "ignore")
        except Exception as e:
            out.append({"page": name, "url": url, "status": f"unreachable: {str(e)[:80]}"}); continue
        txt = re.sub(r"(?s)<(script|style|nav|header|footer).*?</\1>", " ", raw)
        txt = html.unescape(re.sub(r"<[^>]+>", "\n", txt))
        txt = "\n".join(l.strip() for l in txt.splitlines() if len(l.strip()) > 2)
        h = hashlib.sha256(txt.encode()).hexdigest()[:16]
        fn = os.path.join(HOME, "pages", re.sub(r"\W+", "_", name)[:40] + ".txt")
        old = open(fn, encoding="utf-8").read() if os.path.exists(fn) else ""
        status = "new" if name not in seen else ("CHANGED" if seen[name]["hash"] != h else "same")
        added = []
        if status == "CHANGED":
            added = [l for l in difflib.unified_diff(old.splitlines(), txt.splitlines(), lineterm="", n=0)
                     if l.startswith("+") and not l.startswith("+++")][:25]
        dated = [l for l in txt.splitlines() if re.match(r"^(January|February|March|April|May|June|July|August|September|October|November|December) \d{1,2}, 20\d\d", l)][:6]
        open(fn, "w", encoding="utf-8").write(txt)
        seen[name] = {"hash": h, "url": url, "checked": time.strftime("%Y-%m-%d")}
        out.append({"page": name, "url": url, "status": status, "dated_updates": dated, "new_lines": added, "saved_text": fn})
    json.dump(seen, open(os.path.join(HOME, "pages.json"), "w"), indent=1)
    print(json.dumps(out, ensure_ascii=False, indent=1))


def cmd_history():
    lib = _load()
    if not lib:
        print("No past videos registered yet: this is the first one, any style is free."); return
    for v in lib[-12:]:
        print(f"- {v['at']} {v['title']!r}: {v['minutes']} min, structure {v['structure'][:40]}..., "
              f"hook {v['hook_shape']}, style {v['style']}, memes {len(v['meme_at_words'])} {v.get('meme_formats')}")


def cmd_plan():
    lib = _load()[-5:]
    if not lib:
        print(json.dumps({"first_video": True, "rule": "Pick any fresh style; register it after the build."})); return
    used = {k: [v["style"].get(k) for v in lib] for k in ("caption_style", "image_style", "voice")}
    print(json.dumps({
        "avoid_repeating": {
            "hook_shapes_recent": [v["hook_shape"] for v in lib],
            "caption_styles_recent": used["caption_style"], "image_styles_recent": used["image_style"],
            "opening_structure_recent": [v["structure"][:6] for v in lib],
            "meme_formats_recent": [v.get("meme_formats") for v in lib],
            "titles_recent": [v["title"] for v in lib],
        },
        "keep_same": "channel voice/narrator, language, humour level, brand colours: consistency of the narrator is fine",
        "must_change": ["hook shape vs the last video", "opening 6 scenes order", "at least one of caption_style / image_style / music feel",
                        "chapter titles and story angle", "meme formats and their spacing (irregular, at real punchlines)"],
    }, ensure_ascii=False, indent=1))


def cmd_check(spec_path, meta_path=None, video=None):
    spec = json.load(open(spec_path, encoding="utf-8"))
    meta = json.load(open(meta_path, encoding="utf-8")) if meta_path else {}
    fp = fingerprint(spec)
    sc = _scenes(spec)
    fails, warns, ok = [], [], []
    lib = [v for v in _load() if v["title"] != fp["title"]]

    # 1. inauthentic / repetitive vs past videos
    worst = max(((_jacc(fp["shingles"], v["shingles"]), v["title"]) for v in lib), default=(0, ""))
    if worst[0] > 0.25: fails.append(f"script repeats {worst[0]:.0%} of '{worst[1]}' (inauthentic/repetitive risk): rewrite")
    elif worst[0] > 0.10: warns.append(f"script overlaps {worst[0]:.0%} with '{worst[1]}'")
    else: ok.append("script is original vs past videos")
    for v in lib[-3:]:
        r = difflib.SequenceMatcher(None, fp["structure"], v["structure"]).ratio()
        if r > 0.85 and len(fp["structure"]) > 8:
            warns.append(f"scene pattern {r:.0%} same as '{v['title']}': change the order/mix of footage, AI and memes")
    last = lib[-3:]
    if len(last) == 3 and all(v["style"].get("caption_style") == fp["style"].get("caption_style") and
                              v["style"].get("image_style") == fp["style"].get("image_style") and
                              v["hook_shape"] == fp["hook_shape"] for v in last):
        warns.append("same captions + picture style + hook shape as the last 3 videos: looks templated, vary one")

    # 2. meme rhythm must feel human
    m = fp["meme_at_words"]
    if len(m) >= 4:
        gaps = [b - a for a, b in zip(m, m[1:]) if b > a]
        if gaps and statistics.mean(gaps) and statistics.pstdev(gaps) / statistics.mean(gaps) < 0.25:
            warns.append("memes come at a fixed rhythm (robotic): put them only on real punchlines, uneven gaps")
        if len(m) / max(1, len(sc)) > 0.4:
            warns.append(f"{len(m)} memes in {len(sc)} scenes: too many, the story gets lost")
        else: ok.append(f"{len(m)} memes, spacing looks natural")

    # 3. real people never AI-made
    for i, s in enumerate(sc):
        p = " ".join([s.get("prompt") or "", (s.get("meme") or {}).get("prompt", "")]).lower()
        hit = [n for n in REAL_PEOPLE if re.search(r"\b" + re.escape(n) + r"\b", p)]
        if hit: fails.append(f"scene {i + 1}: AI picture of a real person ({', '.join(hit)}): use licensed footage or a generic person")
    # 4. AI disclosure
    realistic = spec.get("image_style") == "realistic" or any("realistic" in (s.get("prompt") or "").lower() for s in sc)
    if realistic:
        if meta and not meta.get("syntheticMedia"):
            fails.append("realistic AI scenes: set syntheticMedia true (YouTube's 'altered or synthetic' label)")
        else: warns.append("realistic AI scenes: tick the AI/synthetic label on upload")
    else: ok.append("pictures are cartoon/meme style: no AI label needed unless a scene looks real")
    # 5. footage credits + sources
    if any(s.get("footage") for s in sc):
        d = (meta.get("description") or "").lower()
        if meta and "credit" not in d and "wikimedia" not in d and "pexels" not in d:
            fails.append("real footage used but the description has no credits: paste _credits.txt at the end")
        else: ok.append("footage credits go in the description")
    if fp["minutes"] > 3 and not spec.get("sources"):
        warns.append("no 'sources' in the spec: list the facts' sources (Wikipedia etc.) in the description")
    # 6. title / metadata
    t = meta.get("title") or spec.get("title", "")
    if len(t) > 100: fails.append("title over 100 characters")
    elif len(t) > 70: warns.append(f"title is {len(t)} chars: gets cut in feeds (keep under 70)")
    letters = [c for c in t if c.isalpha()]
    if letters and sum(c.isupper() for c in letters) / len(letters) > 0.6: warns.append("title mostly CAPS: reads as clickbait")
    cb = [w for w in CLICKBAIT if w in (t + " " + (meta.get("description") or "")).lower()]
    if cb: warns.append(f"clickbait words: {', '.join(cb)}: only if the video truly delivers it")
    if meta and "madeForKids" not in meta: fails.append("meta must say madeForKids true/false (legal requirement)")
    tags = meta.get("tags") or []
    if sum(len(x) + 1 for x in tags) > 500: fails.append("tags over 500 characters")

    passed = not fails
    rep = {"passed": passed, "fails": fails, "warns": warns, "ok": ok, "spec": spec_path, "video": video,
           "minutes_est": fp["minutes"], "at": time.strftime("%Y-%m-%d %H:%M")}
    os.makedirs(HOME, exist_ok=True)
    json.dump(rep, open(os.path.join(HOME, "last_check.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(json.dumps(rep, ensure_ascii=False, indent=1))


def cmd_register(spec_path, vid=None, title=None):
    fp = fingerprint(json.load(open(spec_path, encoding="utf-8")))
    if title: fp["title"] = title
    if vid: fp["video_id"] = vid
    lib = [v for v in _load() if v["title"] != fp["title"]] + [fp]
    _save(lib[-60:])
    print(f"registered '{fp['title']}' ({len(lib)} videos in history)")


def _opt(name):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else None


if __name__ == "__main__":
    c = sys.argv[1] if len(sys.argv) > 1 else ""
    if c == "policies": cmd_policies()
    elif c == "history": cmd_history()
    elif c == "plan": cmd_plan()
    elif c == "check": cmd_check(sys.argv[2], _opt("--meta"), _opt("--video"))
    elif c == "register": cmd_register(sys.argv[2], _opt("--video-id"), _opt("--title"))
    else: print(__doc__)
