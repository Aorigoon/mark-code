#!/usr/bin/env python3
"""markarticle: news/article proof cards and real photos for Mark's videos.

  markarticle.py article URL out.mp4 [--highlight "words"] [--seconds 6] [--size 1920x1080]
      Reads the page (title, site, date, the paragraph with your words),
      takes a real screenshot of it when possible, and animates a clean
      article card over it with a marker sweeping across the highlighted
      words. Shows the source name and link, so viewers see where a fact
      came from. Use for fair-use citing: a short quote, never a whole story.
  markarticle.py article URL out.png ...       still card
  markarticle.py photo "Shehbaz Sharif" out.jpg
      Real photo of a person/place/thing from Wikipedia's free (Wikimedia
      Commons) image, with its credit in out.jpg.credit. Refuses non-free
      images. Use real photos of real people instead of AI-made faces.
"""
import html as _html, json, math, os, re, subprocess, sys, time, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
HOME = os.path.expanduser("~")
FONT_DIRS = [os.path.join(HERE, "fonts"), os.path.join(HOME, ".config", "opencode", "media", "fonts")]
FPS = 30
UA = "MarkApp/1.0 (video research; contact: app user) Python-urllib"


def _get(url, timeout=25, binary=False, headers=None):
    h = {"User-Agent": UA, "Accept-Language": "en"}
    h.update(headers or {})
    r = urllib.request.urlopen(urllib.request.Request(url, headers=h), timeout=timeout)
    data = r.read()
    return data if binary else data.decode(r.headers.get_content_charset() or "utf-8", "replace")


def _font(size, weight=700, serif=False):
    from PIL import ImageFont
    names = ["Montserrat.ttf"] if not serif else ["Montserrat.ttf"]
    for d in FONT_DIRS:
        for n in names:
            p = os.path.join(d, n)
            if os.path.exists(p):
                f = ImageFont.truetype(p, size)
                try:
                    f.set_variation_by_axes([weight])
                except Exception:
                    pass
                return f
    try:
        return ImageFont.load_default(size)
    except TypeError:
        return ImageFont.load_default()


# ------------------------------------------------------------- page reading
def _meta(page, *names):
    for n in names:
        m = re.search(r'<meta[^>]+(?:property|name)=["\']%s["\'][^>]*content=["\']([^"\']+)' % re.escape(n), page, re.I) or \
            re.search(r'<meta[^>]+content=["\']([^"\']+)["\'][^>]*(?:property|name)=["\']%s["\']' % re.escape(n), page, re.I)
        if m:
            return _html.unescape(m.group(1)).strip()
    return ""


def _text(s):
    s = re.sub(r"<(script|style)[\s\S]*?</\1>", " ", s, flags=re.I)
    s = re.sub(r"<(?:[^>\"']|\"[^\"]*\"|'[^']*')*>", "", s)
    s = re.sub(r"\[(?:\d+|[a-z]|citation needed|note \d+)\]", "", _html.unescape(s))
    return re.sub(r"\s+", " ", s).strip()


def read_article(url, highlight=""):
    page = _get(url)
    title = _meta(page, "og:title", "twitter:title") or _text((re.search(r"<title>([\s\S]*?)</title>", page, re.I) or [None, ""])[1])
    host = urllib.parse.urlparse(url).netloc.replace("www.", "")
    site = _meta(page, "og:site_name", "application-name") or ("Wikipedia" if host.endswith("wikipedia.org") else host)
    title = re.sub(r"\s+[-|–]\s+(%s|Wikipedia|BBC News|Reuters)$" % re.escape(site), "", title)
    date = _meta(page, "article:published_time", "og:updated_time", "date", "dc.date", "pubdate")[:10]
    color = _meta(page, "theme-color")
    paras = [_text(p) for p in re.findall(r"<p[^>]*>([\s\S]*?)</p>", page, re.I)]
    paras = [p for p in paras if len(p) > 60]
    para = ""
    if highlight:
        hl = highlight.lower()
        para = next((p for p in paras if hl in p.lower()), "")
    if not para and paras:
        para = paras[0]
    if len(para) > 420:  # keep a short quote around the highlight
        i = para.lower().find(highlight.lower()) if highlight else 0
        a = max(0, (i if i >= 0 else 0) - 160)
        para = ("…" if a else "") + para[a:a + 400].rsplit(" ", 1)[0] + "…"
    return {"title": title[:180], "site": site, "date": date, "paragraph": para, "url": url,
            "color": color if re.match(r"^#[0-9a-fA-F]{6}$", color or "") else ""}


def screenshot(url, out, tries=6):
    """Real screenshot through WordPress mShots (free). False when not ready."""
    shot = "https://s0.wp.com/mshots/v1/" + urllib.parse.quote(url, safe=":/") + "?w=1280&h=960"
    for _ in range(tries):
        try:
            data = _get(shot, timeout=40, binary=True)
            if len(data) > 25000 and data[:3] == b"\xff\xd8\xff":
                open(out, "wb").write(data)
                return True
        except Exception:
            pass
        time.sleep(4)
    return False


# ------------------------------------------------------------- drawing
def _wrap(d, text, font, width):
    words, lines, cur = text.split(), [], ""
    for w in words:
        t = (cur + " " + w).strip()
        if d.textlength(t, font=font) <= width or not cur:
            cur = t
        else:
            lines.append(cur); cur = w
    if cur:
        lines.append(cur)
    return lines


def _hex(c, a=255):
    c = c.lstrip("#")
    return (int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16), a)


def card(info, W, H, highlight="", sweep=1.0, accent=None):
    """The article card as an RGBA image (sweep 0..1 = marker progress)."""
    from PIL import Image, ImageDraw
    u = min(W, H) / 1080
    cw = int(min(W * 0.78, 1500 * u)) if W >= H else int(W * 0.88)
    pad = int(48 * u)
    f_site = _font(int(30 * u), 800); f_title = _font(int(54 * u), 800); f_date = _font(int(26 * u), 500)
    f_body = _font(int(36 * u), 500); f_url = _font(int(24 * u), 500)
    tmp = ImageDraw.Draw(Image.new("RGB", (8, 8)))
    tl = _wrap(tmp, info["title"], f_title, cw - 2 * pad)[:4]
    bl = _wrap(tmp, info["paragraph"], f_body, cw - 2 * pad)[:7]
    lh_t, lh_b = int(66 * u), int(52 * u)
    ch = pad + int(56 * u) + len(tl) * lh_t + int(46 * u) + len(bl) * lh_b + int(70 * u) + pad
    im = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([0, 0, cw - 1, ch - 1], radius=int(26 * u), fill=(255, 255, 255, 255))
    acc = _hex(accent or info.get("color") or "#B80000")
    d.rounded_rectangle([0, 0, cw - 1, int(14 * u)], radius=int(6 * u), fill=acc)
    y = pad
    d.text((pad, y), info["site"].upper(), font=f_site, fill=acc)
    if info.get("date"):
        d.text((cw - pad, y + int(4 * u)), info["date"], font=f_date, fill=(110, 110, 110, 255), anchor="ra")
    y += int(56 * u)
    for l in tl:
        d.text((pad, y), l, font=f_title, fill=(18, 18, 18, 255)); y += lh_t
    y += int(18 * u)
    d.line([pad, y, cw - pad, y], fill=(225, 225, 225, 255), width=max(1, int(2 * u)))
    y += int(28 * u)
    # marker behind the highlighted words, swept left to right across lines
    hl = highlight.lower().split()
    words_pos = []
    yy = y
    for l in bl:
        x = pad
        for w in l.split():
            ww = d.textlength(w, font=f_body)
            words_pos.append((w, x, yy, ww))
            x += ww + d.textlength(" ", font=f_body)
        yy += lh_b
    marks = []
    if hl:
        lw = [re.sub(r"\W", "", w[0].lower()) for w in words_pos]
        target = [re.sub(r"\W", "", h) for h in hl]
        for i in range(len(lw) - len(target) + 1):
            if lw[i:i + len(target)] == target:
                marks = list(range(i, i + len(target))); break
    if marks:
        total = sum(words_pos[i][3] for i in marks)
        left = total * max(0.0, min(1.0, sweep))
        for i in marks:
            w, x, wy, ww = words_pos[i]
            if left <= 0:
                break
            seg = min(ww + d.textlength(" ", font=f_body), left)
            d.rectangle([x - 4 * u, wy + 4 * u, x + seg, wy + lh_b - 6 * u], fill=(255, 225, 0, 255))
            left -= ww
    for i, (w, x, wy, ww) in enumerate(words_pos):
        d.text((x, wy), w, font=f_body, fill=(20, 20, 20, 255) if i in marks else (55, 55, 55, 255))
    y = yy + int(24 * u)
    link = re.sub(r"^https?://(www\.)?", "", info["url"])[:70]
    d.text((pad, y), "Source: " + link, font=f_url, fill=(120, 120, 120, 255))
    return im


def article_clip(spec, out, W=1920, H=1080, seconds=6.0):
    """spec: {"url": ..., "highlight": "words", "accent": "#hex", "screenshot": true}"""
    from PIL import Image, ImageFilter, ImageDraw
    work = os.path.splitext(out)[0] + "_page"
    info = spec.get("info") or read_article(spec["url"], spec.get("highlight", ""))
    shot = work + ".jpg"
    have = os.path.exists(shot) or (spec.get("screenshot", True) and screenshot(spec["url"], shot))
    if have:
        bg = Image.open(shot).convert("RGB")
        r = max(W / bg.width, H / bg.height) * 1.12
        bg = bg.resize((int(bg.width * r), int(bg.height * r)), Image.LANCZOS)
    else:
        bg = Image.new("RGB", (int(W * 1.12), int(H * 1.12)), _hex(info.get("color") or "#20242B")[:3])
    blur = bg.filter(ImageFilter.GaussianBlur(3)).point(lambda v: int(v * 0.55))
    hl = spec.get("highlight", "")
    if not out.lower().endswith(".mp4"):
        frame = blur.crop((0, 0, W, H))
        c = card(info, W, H, hl, 1.0, spec.get("accent"))
        frame.paste(c, ((W - c.width) // 2, (H - c.height) // 2), c)
        frame.save(out, quality=92)
        json.dump(info, open(out + ".json", "w"), ensure_ascii=False)
        return out
    n = max(2, int(seconds * FPS))
    cmd = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS),
           "-i", "-", "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    shadow_cache = {}
    for i in range(n):
        t = i / FPS
        # page: slow push-in; card: slides up at 0.5 s, marker sweeps from 1.2 s
        z = 1 + 0.06 * (t / max(seconds, 0.1))
        bw, bh = int(W * z), int(H * z)
        src = (bg if t < 0.5 else blur)
        if 0.3 < t < 0.7:
            src = Image.blend(bg, blur, (t - 0.3) / 0.4)
        fr = src.resize((int(src.width * z / 1.12), int(src.height * z / 1.12)), Image.BILINEAR)
        ox, oy = (fr.width - W) // 2, min(max(0, fr.height - H), int((fr.height - H) * 0.1))
        frame = fr.crop((ox, oy, ox + W, oy + H))
        a = max(0.0, min(1.0, (t - 0.5) / 0.45))
        if a > 0:
            sweep = max(0.0, min(1.0, (t - 1.2) / 0.9))
            c = card(info, W, H, hl, sweep, spec.get("accent"))
            e = 1 - (1 - a) ** 3
            x = (W - c.width) // 2
            y = int((H - c.height) / 2 + (1 - e) * H * 0.35)
            key = c.size
            if key not in shadow_cache:
                sh = Image.new("L", (c.width + 80, c.height + 80), 0)
                ImageDraw.Draw(sh).rounded_rectangle([40, 50, c.width + 40, c.height + 40], radius=30, fill=150)
                shadow_cache[key] = sh.filter(ImageFilter.GaussianBlur(22))
            sh = shadow_cache[key]
            frame.paste((0, 0, 0), (x - 40, y - 40), sh.point(lambda v: int(v * e)))
            if e < 1:
                c.putalpha(c.getchannel("A").point(lambda v: int(v * e)))
            frame.paste(c, (x, y), c)
        proc.stdin.write(frame.convert("RGB").tobytes())
    proc.stdin.close()
    if proc.wait() != 0:
        raise RuntimeError("ffmpeg failed while writing the article clip")
    json.dump(info, open(out + ".json", "w"), ensure_ascii=False)
    return out


# ------------------------------------------------------------- real photos
def real_photo(name, out, lang="en"):
    """Free photo from Wikipedia's lead image (Commons only). Returns credit."""
    api = f"https://{lang}.wikipedia.org/w/api.php?" + urllib.parse.urlencode({
        "action": "query", "titles": name, "prop": "pageimages", "piprop": "original|name",
        "redirects": 1, "format": "json"})
    pages = json.loads(_get(api))["query"]["pages"]
    pg = next(iter(pages.values()))
    if "original" not in pg:
        # search for the closest article title, then retry once
        s = json.loads(_get(f"https://{lang}.wikipedia.org/w/api.php?" + urllib.parse.urlencode(
            {"action": "query", "list": "search", "srsearch": name, "srlimit": 1, "format": "json"})))
        hits = s["query"]["search"]
        if not hits or hits[0]["title"] == name:
            raise RuntimeError(f"no free photo found for {name}")
        return real_photo(hits[0]["title"], out, lang)
    fname = pg.get("pageimage", "")
    meta = json.loads(_get("https://commons.wikimedia.org/w/api.php?" + urllib.parse.urlencode({
        "action": "query", "titles": "File:" + fname, "prop": "imageinfo", "iiprop": "url|extmetadata",
        "iiurlwidth": 1600, "format": "json"})))
    ip = next(iter(meta["query"]["pages"].values()))
    if "imageinfo" not in ip:
        raise RuntimeError(f"{pg['title']}: the lead image is not free (not on Commons), not using it")
    ii = ip["imageinfo"][0]
    em = ii.get("extmetadata", {})
    lic = _text(em.get("LicenseShortName", {}).get("value", ""))
    artist = _text(em.get("Artist", {}).get("value", ""))[:80]
    url = ii.get("thumburl") or ii["url"]
    open(out, "wb").write(_get(url, binary=True, timeout=60))
    credit = f"{pg['title']}: photo by {artist or 'unknown'}, {lic or 'free licence'}, via Wikimedia Commons ({ii.get('descriptionurl', '')})"
    open(out + ".credit", "w").write(credit)
    return credit


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) < 3:
        print(__doc__); sys.exit(0)

    def opt(k, d=""):
        return a[a.index(k) + 1] if k in a else d
    if a[0] == "article":
        W, H = map(int, opt("--size", "1920x1080").split("x"))
        print(json.dumps({"out": article_clip({"url": a[1], "highlight": opt("--highlight")}, a[2], W, H,
                                              float(opt("--seconds", "6")))}))
    elif a[0] == "photo":
        print(json.dumps({"out": a[2], "credit": real_photo(a[1], a[2])}, ensure_ascii=False))
    else:
        print(__doc__)
