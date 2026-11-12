#!/usr/bin/env python3
"""markmap: real-border maps for Mark's videos, no image model needed.

Countries come from Natural Earth (1:50m, public domain): every country with
its islands, borders as drawn de facto. Highlight any countries, zoom in,
add cities, points, distance lines and labels; get a PNG or an animated MP4.

  markmap.py render spec.json out.mp4|out.png     draw a map
  markmap.py find "pak"                           country names that match
  markmap.py city "lahore"                        city lookup (lat, lon)

spec.json (all keys optional except highlight or focus):
{
  "size": "1920x1080",                 // or 1080x1920 for Shorts
  "theme": "dark",                     // dark | light | parchment | blue | night-gold
  "highlight": ["Pakistan", {"country": "Tajikistan", "color": "#FFB000", "label": "TAJIKISTAN"}],
  "focus": ["Pakistan", "Tajikistan"], // what to zoom to (default: highlighted + points)
  "pad": 0.3,                          // space around the focus (fraction)
  "dim_others": true,                  // grey the rest so highlights pop
  "labels": true,                      // country name tags on highlighted countries
  "points": [{"city": "Lahore"}, {"lat": 37.0, "lon": 72.6, "label": "Wakhan Corridor"}],
  "lines": [{"from": {"lat": 37.1, "lon": 72.0}, "to": "Pakistan", "label": "auto"}],   // auto = "16 km apart"
  "title": "5 PAIRS THAT LOOK CONNECTED", "subtitle": "Kazakhstan & Mongolia",
  "seconds": 5, "zoom_from": 2.5,      // start this many times wider, then zoom in
  "start": "region"                    // region | world | none (no zoom)
}
"""
import gzip, json, math, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
HOME = os.path.expanduser("~")
FONT_DIRS = [os.path.join(HERE, "fonts"), os.path.join(HOME, ".config", "opencode", "media", "fonts")]
FPS = 30

THEMES = {
    "dark": dict(ocean="#0A0E13", land="#1C2229", border="#3A434E", dim="#151A20", hl="#FFB000",
                 hl_edge="#FFE29A", text="#FFFFFF", tag="#000000", vignette=0.85),
    "night-gold": dict(ocean="#05070A", land="#151A1F", border="#2B323A", dim="#101418", hl="#F5A623",
                       hl_edge="#FFD58A", text="#FFFFFF", tag="#111111", vignette=0.95),
    "light": dict(ocean="#CFE4F3", land="#F5F1E8", border="#B8AE9E", dim="#E7E2D7", hl="#E5483B",
                  hl_edge="#9E2A20", text="#1B1B1B", tag="#FFFFFF", vignette=0.25),
    "parchment": dict(ocean="#D6C59C", land="#EEE1BE", border="#9A845D", dim="#E3D5B0", hl="#B83227",
                      hl_edge="#6E1C15", text="#2A1E10", tag="#F7EDD3", vignette=0.55),
    "blue": dict(ocean="#0D2744", land="#2A4767", border="#5D7FA5", dim="#203A57", hl="#FFD23F",
                 hl_edge="#FFF0B3", text="#FFFFFF", tag="#0B1E33", vignette=0.6),
}

_WORLD = None
_CITIES = None


def world():
    global _WORLD
    if _WORLD is None:
        _WORLD = json.load(gzip.open(os.path.join(HERE, "markmap_world.json.gz"), "rt", encoding="utf8"))
        for c in _WORLD:
            c["bb"] = [_bbox(p[0]) for p in c["g"]]
    return _WORLD


def cities():
    global _CITIES
    if _CITIES is None:
        _CITIES = json.load(gzip.open(os.path.join(HERE, "markmap_cities.json.gz"), "rt", encoding="utf8"))
    return _CITIES


def _bbox(ring):
    xs = [p[0] for p in ring]; ys = [p[1] for p in ring]
    return [min(xs), min(ys), max(xs), max(ys)]


def _norm(s):
    return "".join(ch for ch in str(s).lower() if ch.isalnum())


def find_country(name):
    """Best match by name, other names, ISO/ADM0 code, or Urdu/Hindi name."""
    q = _norm(name)
    if not q:
        return None
    best = None
    for c in world():
        keys = [c["n"], c["a3"], c["iso"], c.get("ur") or "", c.get("hi") or ""] + c.get("alt", [])
        ks = [_norm(k) for k in keys if k]
        if q in ks:
            return c
        if best is None and any(k.startswith(q) for k in ks):
            best = c
    if best is None:
        for c in world():
            if any(q in _norm(k) for k in [c["n"]] + c.get("alt", [])):
                return c
    return best


def find_city(name, country=None):
    q = _norm(name)
    hits = [c for c in cities() if _norm(c[0]) == q and (not country or _norm(country) in _norm(c[1]))]
    if not hits:
        hits = [c for c in cities() if _norm(c[0]).startswith(q)]
    return max(hits, key=lambda c: c[4]) if hits else None


# ------------------------------------------------------------- projection
def merc(lon, lat):
    lat = max(-85.0, min(85.0, lat))
    return lon, math.degrees(math.log(math.tan(math.pi / 4 + math.radians(lat) / 2)))


def main_parts(c):
    """Polygons near the country's label point (drops far overseas bits)."""
    out = [i for i, b in enumerate(c["bb"]) if abs((b[0] + b[2]) / 2 - c["lx"]) < 25 and abs((b[1] + b[3]) / 2 - c["ly"]) < 20]
    return out or list(range(len(c["g"])))


def haversine(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 6371.0 * 2 * math.asin(math.sqrt(h))


def _hex(c, a=255):
    c = c.lstrip("#")
    return (int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16), a)


def _font(size, bold=True):
    from PIL import ImageFont
    for d in FONT_DIRS:
        for n in (["Anton-Regular.ttf"] if bold else []) + ["Montserrat.ttf"]:
            p = os.path.join(d, n)
            if os.path.exists(p):
                try:
                    f = ImageFont.truetype(p, size)
                    if n == "Montserrat.ttf":
                        try:
                            f.set_variation_by_axes([800 if bold else 600])
                        except Exception:
                            pass
                    return f
                except Exception:
                    pass
    try:
        return ImageFont.load_default(size)
    except TypeError:
        return ImageFont.load_default()


class View:
    """Projected bbox -> pixels."""

    def __init__(self, x0, y0, x1, y1, W, H):
        self.x0, self.y0, self.x1, self.y1, self.W, self.H = x0, y0, x1, y1, W, H
        self.sx = W / (x1 - x0); self.sy = H / (y1 - y0)

    def px(self, lon, lat):
        x, y = merc(lon, lat)
        return (x - self.x0) * self.sx, (self.y1 - y) * self.sy

    def lonlat_box(self):
        return self.x0, self.x1


def fit(bb, W, H, pad):
    x0, y0, x1, y1 = bb
    w = max(x1 - x0, 0.5); h = max(y1 - y0, 0.5)
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    w *= 1 + 2 * pad; h *= 1 + 2 * pad
    if w / h < W / H:
        w = h * W / H
    else:
        h = w * H / W
    return [cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2]


def scale_box(b, k):
    cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
    w, h = (b[2] - b[0]) * k / 2, (b[3] - b[1]) * k / 2
    return [cx - w, cy - h, cx + w, cy + h]


def lerp_box(a, b, t):
    # zoom feels even when the width changes geometrically
    wa, wb = a[2] - a[0], b[2] - b[0]
    w = wa * (wb / wa) ** t
    h = w * (a[3] - a[1]) / wa
    cx = (a[0] + a[2]) / 2 + ((b[0] + b[2]) / 2 - (a[0] + a[2]) / 2) * t
    cy = (a[1] + a[3]) / 2 + ((b[1] + b[3]) / 2 - (a[1] + a[3]) / 2) * t
    return [cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2]


def ease(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------- spec
def resolve(spec):
    th = dict(THEMES.get(spec.get("theme", "dark"), THEMES["dark"]))
    hls = []
    for h in spec.get("highlight", []):
        h = {"country": h} if isinstance(h, str) else dict(h)
        c = find_country(h["country"])
        if not c:
            raise SystemExit(f"country not found: {h['country']} (try: markmap.py find {h['country']})")
        lab = h.get("label", True)
        hls.append({"c": c, "color": h.get("color", th["hl"]),
                    "label": (c["n"].upper() if lab is True else (lab or "")), "alpha": float(h.get("alpha", 1.0))})

    def where(p):
        if isinstance(p, str):
            ct = find_city(p)
            if ct:
                return ct[2], ct[3], ct[0]
            c = find_country(p)
            if c:
                return c["ly"], c["lx"], c["n"]
            raise SystemExit(f"place not found: {p}")
        if "city" in p:
            ct = find_city(p["city"], p.get("country"))
            if not ct:
                raise SystemExit(f"city not found: {p['city']}")
            return ct[2], ct[3], p.get("label", ct[0])
        if "country" in p:
            c = find_country(p["country"])
            return c["ly"], c["lx"], p.get("label", c["n"])
        return float(p["lat"]), float(p["lon"]), p.get("label", "")

    pts = []
    for p in spec.get("points", []):
        la, lo, lab = where(p)
        pts.append({"lat": la, "lon": lo, "label": (p.get("label", lab) if isinstance(p, dict) else lab) or "",
                    "color": (p.get("color") if isinstance(p, dict) else None) or "#FFFFFF"})
    lines = []
    for l in spec.get("lines", []):
        a = where(l["from"]); b = where(l["to"])
        lab = l.get("label", "auto")
        if lab == "auto":
            km = haversine(a, b)
            lab = (f"{km:,.0f} km apart" if km >= 10 else f"{km:.1f} km apart" if km >= 1
                   else f"{km * 1000:,.0f} metres apart")
        lines.append({"a": a, "b": b, "label": lab or "", "dashed": bool(l.get("dashed", False))})
    # zoom target
    boxes = []
    focus = spec.get("focus")
    fc = [find_country(f) for f in focus] if focus else [h["c"] for h in hls]
    for c in fc:
        if c:
            for i in main_parts(c):
                b = c["bb"][i]; boxes.append(list(merc(b[0], b[1])) + list(merc(b[2], b[3])))
    for p in pts:
        x, y = merc(p["lon"], p["lat"]); boxes.append([x - 1, y - 1, x + 1, y + 1])
    for l in lines:
        for la, lo, _ in (l["a"], l["b"]):
            x, y = merc(lo, la); boxes.append([x - 1, y - 1, x + 1, y + 1])
    if not boxes:
        boxes = [[-170, -60, 180, 80]]
    bb = [min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes)]
    return th, hls, pts, lines, bb


# ------------------------------------------------------------- drawing
def draw_land(view, W, H, th, hls=(), dim=True, hl_alpha=1.0, ss=1):
    """Base map (and highlighted countries at hl_alpha) as an RGB image W x H."""
    from PIL import Image, ImageDraw, ImageFilter
    Ws, Hs = W * ss, H * ss
    v = View(view[0], view[1], view[2], view[3], Ws, Hs)
    img = Image.new("RGB", (Ws, Hs), _hex(th["ocean"])[:3])
    d = ImageDraw.Draw(img)
    hl_ids = {id(h["c"]) for h in hls}
    land = _hex(th["dim"] if (dim and hls) else th["land"])[:3]
    bw = max(1, int(1.2 * ss))
    lon0, lon1 = view[0], view[2]
    lat_lo = math.degrees(2 * math.atan(math.exp(math.radians(view[1]))) - math.pi / 2)
    lat_hi = math.degrees(2 * math.atan(math.exp(math.radians(view[3]))) - math.pi / 2)

    def visible(b):
        return not (b[2] < lon0 or b[0] > lon1 or b[3] < lat_lo or b[1] > lat_hi)

    def poly(c, i):
        out = []
        for ring in c["g"][i]:
            out.append([v.px(x, y) for x, y in ring])
        return out

    for c in world():
        for i, b in enumerate(c["bb"]):
            if not visible(b):
                continue
            rings = poly(c, i)
            if len(rings[0]) > 2:
                d.polygon(rings[0], fill=land, outline=_hex(th["border"])[:3], width=bw)
            for hole in rings[1:]:
                if len(hole) > 2:
                    d.polygon(hole, fill=_hex(th["ocean"])[:3])
    if hls and hl_alpha > 0:
        layer = Image.new("RGBA", (Ws, Hs), (0, 0, 0, 0))
        ld = ImageDraw.Draw(layer)
        edge = Image.new("L", (Ws, Hs), 0)
        ed = ImageDraw.Draw(edge)
        for h in hls:
            col = _hex(h["color"], int(255 * h["alpha"]))
            for i, b in enumerate(h["c"]["bb"]):
                if not visible(b):
                    continue
                rings = poly(h["c"], i)
                if len(rings[0]) > 2:
                    ld.polygon(rings[0], fill=col)
                    ed.line(rings[0] + [rings[0][0]], fill=255, width=max(2, int(2.2 * ss)))
                for hole in rings[1:]:
                    if len(hole) > 2:
                        ld.polygon(hole, fill=(0, 0, 0, 0))
        glow = edge.filter(ImageFilter.GaussianBlur(10 * ss)).point(lambda a: min(255, int(a * 2.2)))
        gl = Image.new("RGBA", (Ws, Hs), _hex(th["hl"], 0))
        gl.putalpha(glow.point(lambda a: int(a * 0.55)))
        edge_l = Image.new("RGBA", (Ws, Hs), _hex(th["hl_edge"]))
        edge_l.putalpha(edge)
        layer = Image.alpha_composite(Image.alpha_composite(gl, layer), edge_l)
        if hl_alpha < 1:
            layer.putalpha(layer.getchannel("A").point(lambda a: int(a * hl_alpha)))
        img = Image.alpha_composite(img.convert("RGBA"), layer).convert("RGB")
    if ss > 1:
        img = img.resize((W, H), Image.LANCZOS)
    return img


def vignette(W, H, strength):
    from PIL import Image, ImageDraw, ImageFilter
    m = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(m)
    d.ellipse([-W * 0.18, -H * 0.25, W * 1.18, H * 1.25], fill=255)
    m = m.filter(ImageFilter.GaussianBlur(min(W, H) * 0.12))
    return m.point(lambda a: int(255 - (255 - a) * strength))


def tag(d, xy, text, font, th, anchor="mm", pad=(14, 8), alpha=255, bg=None):
    if not text:
        return
    x, y = xy
    l, t, r, b = d.textbbox((x, y), text, font=font, anchor=anchor)
    bgc = _hex(bg or th["tag"], int(200 * alpha / 255))
    d.rounded_rectangle([l - pad[0], t - pad[1], r + pad[0], b + pad[1]], radius=10, fill=bgc)
    d.text((x, y), text, font=font, anchor=anchor, fill=_hex(th["text"] if not bg else "#FFFFFF", alpha))


def overlays(img, view, th, hls, pts, lines, t_label, t_points, t_lines, title, subtitle, W, H, pulse=0.0):
    """Labels, points and lines on top of a frame (all in screen space)."""
    from PIL import Image, ImageDraw
    v = View(view[0], view[1], view[2], view[3], W, H)
    o = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(o)
    u = min(W, H) / 1080
    f_tag = _font(int(44 * u)); f_small = _font(int(34 * u)); f_title = _font(int(40 * u), bold=False)
    for k, l in enumerate(lines):
        p = ease(t_lines - k * 0.35)
        if p <= 0:
            continue
        ax, ay = v.px(l["a"][1], l["a"][0]); bx, by = v.px(l["b"][1], l["b"][0])
        ex, ey = ax + (bx - ax) * p, ay + (by - ay) * p
        col = _hex(th["text"])
        if l["dashed"]:
            n = 24
            for i in range(n):
                if i % 2 == 0 and i / n < p:
                    t0, t1 = i / n, min((i + 1) / n, p)
                    d.line([ax + (bx - ax) * t0, ay + (by - ay) * t0, ax + (bx - ax) * t1, ay + (by - ay) * t1],
                           fill=col, width=max(2, int(4 * u)))
        else:
            d.line([ax, ay, ex, ey], fill=col, width=max(2, int(4 * u)))
        for x, y in ((ax, ay), (ex, ey)):
            r = 7 * u
            d.ellipse([x - r, y - r, x + r, y + r], fill=col)
        if p >= 1 and l["label"]:
            mx, my = (ax + bx) / 2, (ay + by) / 2
            ox, oy = mx - 50 * u, my - 80 * u  # up-left, away from point labels (right)
            d.line([mx, my, ox, oy], fill=col, width=max(1, int(2 * u)))
            tag(d, (ox, oy), l["label"], f_small, th, anchor="rb", pad=(10, 6))
    for k, p in enumerate(pts):
        a = ease(t_points - k * 0.25)
        if a <= 0:
            continue
        x, y = v.px(p["lon"], p["lat"])
        r = (8 + 6 * a) * u
        rr = r * (1.6 + 0.8 * pulse)
        d.ellipse([x - rr, y - rr, x + rr, y + rr], outline=_hex(p["color"], int(140 * (1 - pulse) * a)), width=max(2, int(3 * u)))
        d.ellipse([x - r, y - r, x + r, y + r], fill=_hex(p["color"], int(255 * a)), outline=_hex("#000000", int(200 * a)), width=2)
        if p["label"]:
            tag(d, (x + r + 12 * u, y), p["label"], f_small, th, anchor="lm", pad=(10, 6), alpha=int(255 * a))
    if t_label > 0:
        a = int(255 * ease(t_label))
        for h in hls:
            if h["label"]:
                x, y = v.px(h["c"]["lx"], h["c"]["ly"])
                if 0 <= x <= W and 0 <= y <= H:
                    tag(d, (x, y), h["label"], f_tag, th, alpha=a)
    if title:
        d.text((int(56 * u), int(60 * u)), title.upper(), font=f_title, fill=_hex(th["text"]), anchor="lt")
    if subtitle:
        tag(d, (int(56 * u), int(130 * u)), subtitle.upper(), f_small, th, anchor="lt", pad=(10, 6))
    return Image.alpha_composite(img.convert("RGBA"), o).convert("RGB")


def render(spec, out, W=None, H=None, seconds=None):
    """Draws the map. out .png/.jpg = still, .mp4 = animated. Returns out."""
    from PIL import Image
    if W is None or H is None:
        W, H = map(int, str(spec.get("size", "1920x1080")).lower().split("x"))
    th, hls, pts, lines, bb = resolve(spec)
    target = fit(bb, W, H, float(spec.get("pad", 0.3)))
    dim = spec.get("dim_others", True)
    labels = spec.get("labels", True)
    hls_l = hls if labels else [dict(h, label="") for h in hls]
    vig = vignette(W, H, th["vignette"])
    black = Image.new("RGB", (W, H), (0, 0, 0))

    def finish(im):
        return Image.composite(im, black, vig)

    title, sub = spec.get("title", ""), spec.get("subtitle", "")
    final_hl = draw_land(target, W, H, th, hls, dim, 1.0, ss=2)
    if not out.lower().endswith(".mp4"):
        im = overlays(final_hl, target, th, hls_l, pts, lines, 1, 9, 9, title, sub, W, H)
        finish(im).save(out, quality=92)
        return out
    secs = float(seconds or spec.get("seconds", 5))
    n = max(int(secs * FPS), 2)
    start_mode = spec.get("start", "region")
    zoom = float(spec.get("zoom_from", 2.5))
    if start_mode == "world":
        start = fit([-170, -58, 180, 78], W, H, 0)
        zoom = max(1.0, (start[2] - start[0]) / (target[2] - target[0]))
    else:
        start = scale_box(target, zoom)
    z_end = 0.0 if start_mode == "none" or zoom <= 1.01 else min(1.8, secs * 0.35)
    # Zoom frames come from one big canvas covering the start view.
    canvas = cv = None
    if z_end > 0:
        k = min(zoom, 2.6)  # canvas scale (memory on phones), target crisp from final frame
        cw, ch = int(W * k), int(H * k)
        cv = start
        canvas = draw_land(start, cw, ch, th, (), dim, 0, ss=1)
    base_target = draw_land(target, W, H, th, hls, dim, 0.0, ss=2)
    cmd = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS),
           "-i", "-", "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    hl_t0 = z_end + 0.1
    for i in range(n):
        t = i / FPS
        if canvas is not None and t < z_end:
            p = ease(t / z_end)
            vb = lerp_box(start, target, p)
            cwid, chei = canvas.size
            sx = cwid / (cv[2] - cv[0]); sy = chei / (cv[3] - cv[1])
            crop = (int((vb[0] - cv[0]) * sx), int((cv[3] - vb[3]) * sy), int((vb[2] - cv[0]) * sx), int((cv[3] - vb[1]) * sy))
            fr = canvas.crop(crop).resize((W, H), Image.BILINEAR)
            if t > z_end - 0.2:  # blend into the sharp final frame
                fr = Image.blend(fr, base_target, (t - (z_end - 0.2)) / 0.2)
            frame = overlays(fr, vb, th, [], [], [], 0, 0, 0, title, sub, W, H)
        else:
            a = ease((t - hl_t0) / 0.45)
            fr = Image.blend(base_target, final_hl, a) if a < 1 else final_hl
            frame = overlays(fr, target, th, hls_l, pts, lines, (t - hl_t0 - 0.2) / 0.4, (t - hl_t0 - 0.4) / 0.4,
                             (t - hl_t0 - 0.5) / 0.7, title, sub, W, H, pulse=(t * 0.8) % 1.0)
        proc.stdin.write(finish(frame).tobytes())
    proc.stdin.close()
    if proc.wait() != 0:
        raise RuntimeError("ffmpeg failed while writing the map video")
    return out


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a:
        print(__doc__); sys.exit(0)
    if a[0] == "render":
        spec = json.load(open(a[1])) if a[1].endswith(".json") else json.loads(a[1])
        print(json.dumps({"out": render(spec, a[2])}))
    elif a[0] == "find":
        q = _norm(a[1])
        for c in world():
            if any(q in _norm(k) for k in [c["n"], c["a3"]] + c.get("alt", [])):
                print(json.dumps({"name": c["n"], "code": c["a3"], "continent": c["c"]}, ensure_ascii=False))
    elif a[0] == "city":
        c = find_city(a[1], a[2] if len(a) > 2 else None)
        print(json.dumps({"name": c[0], "country": c[1], "lat": c[2], "lon": c[3]} if c else {"error": "not found"}))
    else:
        print(__doc__)
