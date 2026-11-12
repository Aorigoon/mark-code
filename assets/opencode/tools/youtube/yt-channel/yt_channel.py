#!/usr/bin/env python3
"""yt_channel.py - read a YouTube channel and write a data report for the yt-* skills.

    python3 yt_channel.py <channel url | @handle | channel id> [--max 100] [--tz Asia/Karachi]
    python3 yt_channel.py compare <channel> <channel> ...      # competitors -> collected.json for yt-viral

With YOUTUBE_API_KEY (free, Google Cloud -> YouTube Data API v3) it reads up to --max uploads with
tags, durations, likes and comments. Without a key it falls back to the public RSS feed (last 15
videos, views and descriptions, no tags).

Writes into ~/.config/opencode/mark-tools/youtube/<channel>/ :
    videos.json     every video with its numbers (also the collected.json format swipe.py reads)
    report.md       outliers, best upload day/hour, keywords, description/tag/title issues
Never uploads or changes anything.
"""
import json, os, re, statistics, sys, urllib.parse, urllib.request, datetime as dt
from collections import Counter

HOME = os.path.expanduser("~")
OUT = os.path.join(HOME, ".config", "opencode", "youtube")
KEY = os.environ.get("YOUTUBE_API_KEY", "")
UA = {"User-Agent": "Mozilla/5.0", "Accept-Language": "en", "Cookie": "CONSENT=YES+1"}
STOP = set("the a an and or of to in on for with is are was be this that it you your my how why what when who "
           "i we they he she from at by vs not do does did can will just about into".split())


def get(url, raw=False):
    r = urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=40).read()
    return r if raw else json.loads(r)


def api(path, **q):
    q["key"] = KEY
    return get(f"https://www.googleapis.com/youtube/v3/{path}?{urllib.parse.urlencode(q)}")


def resolve(ch):
    ch = ch.strip()
    m = re.search(r"(UC[\w-]{22})", ch)
    if m:
        return m.group(1)
    if re.search(r"(watch\?v=|youtu\.be/|/shorts/)", ch):  # a video link -> its channel
        ch = get("https://www.youtube.com/oembed?format=json&url=" + urllib.parse.quote(ch, safe=""))["author_url"]
    handle = re.search(r"@([\w.\-]+)", ch)
    if KEY and handle:
        it = api("channels", part="id", forHandle="@" + handle.group(1)).get("items", [])
        if it:
            return it[0]["id"]
    url = ch if ch.startswith("http") else "https://www.youtube.com/" + (ch if ch.startswith("@") else "@" + ch)
    url = url.rstrip("/") + ("/about" if "/@" in url and not url.endswith("/about") else "")
    html = get(url, raw=True).decode("utf-8", "ignore")
    m = re.search(r'"(?:channelId|externalId)":"(UC[\w-]{22})"', html) or re.search(r"channel/(UC[\w-]{22})", html)
    if not m:
        sys.exit(f"could not find the channel for {ch}")
    return m.group(1)


def iso_dur(s):
    m = re.fullmatch(r"P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?", s or "")
    if not m:
        return 0
    d, h, mi, se = (int(x or 0) for x in m.groups())
    return d * 86400 + h * 3600 + mi * 60 + se


def with_key(cid, maxn):
    c = api("channels", part="snippet,statistics,contentDetails", id=cid)["items"][0]
    up = c["contentDetails"]["relatedPlaylists"]["uploads"]
    ids, tok = [], None
    while len(ids) < maxn:
        q = dict(part="contentDetails", playlistId=up, maxResults=50)
        if tok:
            q["pageToken"] = tok
        r = api("playlistItems", **q)
        ids += [i["contentDetails"]["videoId"] for i in r.get("items", [])]
        tok = r.get("nextPageToken")
        if not tok:
            break
    vids = []
    for k in range(0, min(len(ids), maxn), 50):
        r = api("videos", part="snippet,statistics,contentDetails", id=",".join(ids[k:k + 50]))
        for v in r.get("items", []):
            sn, st = v["snippet"], v.get("statistics", {})
            vids.append({"id": v["id"], "title": sn["title"], "published": sn["publishedAt"],
                         "description": sn.get("description", ""), "tags": sn.get("tags", []),
                         "views": int(st.get("viewCount", 0)), "likes": int(st.get("likeCount", 0)),
                         "comments": int(st.get("commentCount", 0)),
                         "duration": iso_dur(v["contentDetails"].get("duration"))})
    info = {"title": c["snippet"]["title"], "subscribers": int(c["statistics"].get("subscriberCount", 0)),
            "videos": int(c["statistics"].get("videoCount", 0)), "views": int(c["statistics"].get("viewCount", 0)),
            "description": c["snippet"].get("description", ""), "source": "YouTube Data API"}
    return info, vids


def without_key(cid):
    x = get(f"https://www.youtube.com/feeds/videos.xml?channel_id={cid}", raw=True).decode("utf-8", "ignore")
    title = re.search(r"<title>(.*?)</title>", x).group(1)
    vids = []
    for e in re.findall(r"<entry>(.*?)</entry>", x, re.S):
        g = lambda p: (re.search(p, e, re.S) or [None, ""])[1]
        vids.append({"id": g(r"<yt:videoId>(.*?)<"), "title": g(r"<title>(.*?)</title>"),
                     "published": g(r"<published>(.*?)<"), "description": g(r"<media:description>(.*?)</media:description>"),
                     "tags": [], "views": int(g(r'views="(\d+)"') or 0), "likes": int(g(r'count="(\d+)"') or 0),
                     "comments": 0, "duration": 0})
    return {"title": title, "source": "public RSS (last 15, no tags; add YOUTUBE_API_KEY for full data)"}, vids


def analyse(info, vids, tz):
    try:
        from zoneinfo import ZoneInfo
        Z = ZoneInfo(tz)
    except Exception:
        Z = dt.timezone(dt.timedelta(hours=5)); tz = "UTC+5"
    now = dt.datetime.now(dt.timezone.utc)
    for v in vids:
        p = dt.datetime.fromisoformat(v["published"].replace("Z", "+00:00"))
        v["age_days"] = max(1, (now - p).days)
        v["views_per_day"] = round(v["views"] / v["age_days"], 1)
        loc = p.astimezone(Z); v["weekday"] = loc.strftime("%A"); v["hour"] = loc.hour
        v["short"] = 0 < v["duration"] <= 180 or "#shorts" in (v["title"] + v["description"]).lower()
        v["url"] = f"https://www.youtube.com/watch?v={v['id']}"
        v["channel"] = info["title"]
    L = []
    L.append(f"# {info['title']}: channel report\n")
    L.append(f"Source: {info['source']}. {len(vids)} videos read. Times in {tz}.\n")
    if info.get("subscribers"):
        L.append(f"Subscribers {info['subscribers']:,} · videos {info['videos']:,} · total views {info['views']:,}\n")
    for label, group in (("Long videos", [v for v in vids if not v["short"]]), ("Shorts", [v for v in vids if v["short"]])):
        if len(group) < 3:
            continue
        med = statistics.median(v["views"] for v in group) or 1
        for v in group:
            v["multiple"] = round(v["views"] / med, 2)
        L.append(f"\n## {label} ({len(group)}), median views {int(med):,}\n")
        top = sorted(group, key=lambda v: -v["multiple"])
        L.append("Best vs the channel's own median:\n")
        for v in top[:8]:
            L.append(f"- {v['multiple']}x · {v['views']:,} views · {v['title']} ({v['published'][:10]})")
        L.append("\nWeakest:\n")
        for v in top[-5:]:
            L.append(f"- {v['multiple']}x · {v['views']:,} views · {v['title']}")
        days = {}
        for v in group:
            days.setdefault(v["weekday"], []).append(v["multiple"])
        L.append("\nUpload day (median multiple, videos):\n")
        for d_, ms in sorted(days.items(), key=lambda kv: -statistics.median(kv[1])):
            L.append(f"- {d_}: {statistics.median(ms):.2f}x ({len(ms)})")
        hours = {}
        for v in group:
            hours.setdefault(f"{v['hour']:02d}:00-{(v['hour'] + 1) % 24:02d}:00", []).append(v["multiple"])
        good = sorted(((statistics.median(m), h, len(m)) for h, m in hours.items() if len(m) >= 2), reverse=True)[:4]
        if good:
            L.append("\nUpload hour (2+ videos):\n")
            for m, h, n in good:
                L.append(f"- {h}: {m:.2f}x ({n})")
    words = Counter()
    for v in vids:
        for w in re.findall(r"[\w']+", v["title"].lower()):
            if len(w) > 2 and w not in STOP:
                words[w] += 1
    L.append("\n## Title words used most\n")
    L.append(", ".join(f"{w} ({n})" for w, n in words.most_common(20)))
    tags = Counter(t.lower() for v in vids for t in v["tags"])
    if tags:
        L.append("\n\n## Tags used most\n")
        L.append(", ".join(f"{t} ({n})" for t, n in tags.most_common(25)))
    issues = []
    for v in vids:
        p = []
        if len(v["title"]) > 70: p.append(f"title {len(v['title'])} chars (cut off in feed)")
        if len(v["description"]) < 200: p.append(f"description only {len(v['description'])} chars")
        if not v["short"] and v["duration"] > 480 and not re.search(r"\b0?0:00\b", v["description"]): p.append("no chapters")
        if KEY and not v["tags"]: p.append("no tags")
        if KEY and len(v["tags"]) > 25: p.append(f"{len(v['tags'])} tags (too many)")
        if p: issues.append(f"- {v['title'][:60]}: " + "; ".join(p))
    L.append(f"\n\n## Fix list ({len(issues)} videos)\n")
    L += issues[:40] or ["Nothing obvious."]
    return "\n".join(L) + "\n"


def run(ch, maxn, tz):
    cid = resolve(ch)
    info, vids = with_key(cid, maxn) if KEY else without_key(cid)
    if not vids:
        sys.exit("channel has no public videos")
    rep = analyse(info, vids, tz)
    d = os.path.join(OUT, re.sub(r"[^\w-]+", "_", info["title"])[:40] or cid); os.makedirs(d, exist_ok=True)
    json.dump(vids, open(os.path.join(d, "videos.json"), "w"), indent=1, ensure_ascii=False)
    open(os.path.join(d, "report.md"), "w").write(rep)
    return d, info, vids, rep


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a:
        print(__doc__); sys.exit(0)
    maxn = int(a[a.index("--max") + 1]) if "--max" in a else 100
    tz = a[a.index("--tz") + 1] if "--tz" in a else "Asia/Karachi"
    a = [x for i, x in enumerate(a) if x not in ("--max", "--tz") and (i == 0 or a[i - 1] not in ("--max", "--tz"))]
    if a[0] == "compare":
        allv = []
        for ch in a[1:]:
            d, info, vids, _ = run(ch, min(maxn, 50), tz); allv += vids
            print(f"{info['title']}: {len(vids)} videos -> {d}")
        p = os.path.join(OUT, "collected.json"); json.dump(allv, open(p, "w"), ensure_ascii=False)
        print(f"collected -> {p}  (next: python3 ~/.config/opencode/mark-tools/youtube/yt-viral/swipe.py {p} --min 2)")
    else:
        d, info, vids, rep = run(a[0], maxn, tz)
        print(rep); print(f"\nsaved: {d}/report.md and {d}/videos.json")
