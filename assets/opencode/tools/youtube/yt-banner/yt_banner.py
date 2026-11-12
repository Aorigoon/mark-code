#!/usr/bin/env python3
"""Mark YouTube banner + profile picture maker (uses markvideo's image engine + Pillow).

  yt_banner.py banner spec.json     -> banner.png (2560x1440, < 6 MB) + banner_preview.png (safe zones drawn)
  yt_banner.py profile spec.json    -> profile.png (800x800, circle-safe) + profile_preview.png
  yt_banner.py both spec.json
  yt_banner.py fit any_banner.png    -> any_banner_fixed.png: whole design shrunk into the safe area (+ check)
  yt_banner.py check any_banner.png  -> zones.jpg (YouTube safe areas drawn) + devices.jpg (desktop/tablet/mobile/TV views)

spec.json:
{
  "name": "Paisa Pandit",                 // channel name, drawn big in the safe area
  "tagline": "Har hafte nayi kahani",      // small line under the name (optional)
  "schedule": "New video: Sat & Wed",     // optional chip
  "style": "cartoon",                     // cartoon | anime | 3d | comic | realistic | your own words
  "background": "a busy desi market street at golden hour, money notes flying",   // no people in the middle
  "palette": ["#FFD23F", "#111111"],      // [accent, dark]
  "font": "Anton",                        // Anton | Montserrat
  "characters": [                          // drawn one by one on white, cut out, placed on the canvas
    {"prompt": "chubby uncle with a calculator, shocked face", "side": "left",  "scale": 1.0},
    {"prompt": "young guy in hoodie pointing at a rising chart", "side": "right", "scale": 1.0},
    {"prompt": "cute cartoon goat with sunglasses", "side": "far-right", "scale": 0.7}
  ],
  "profile": {"character": 0, "bg": "#FFD23F"}   // which character becomes the profile picture (or "prompt": "...")
}
sides: far-left | left | right | far-right (inside the desktop band, beside the text) | center (profile only)
Safe area (all devices) = centre 1546x423. Desktop shows 2560x423. TV shows the whole 2560x1440.
Never draw real people (no Putin/Trump/Modi...): generic characters, animals, objects only.
"""
import importlib.util, json, os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 2560, 1440
SAFE = (507, 508, 2053, 931)          # 1546 x 423, centred
DESK = (0, 508, 2560, 931)            # 2560 x 423
MV = os.path.expanduser("~/.config/opencode/media/markvideo.py")
FONTS = os.path.expanduser("~/.config/opencode/media/fonts")


def _mv():
    spec = importlib.util.spec_from_file_location("markvideo", MV)
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    return m


def _font(name, size):
    for f in ([f"{name}-Regular.ttf", f"{name}.ttf"] + ["Anton-Regular.ttf", "Montserrat.ttf"]):
        p = os.path.join(FONTS, f)
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def _hex(c):
    c = c.lstrip("#"); return tuple(int(c[i:i + 2], 16) for i in (0, 2, 4))


def _cutout(path):
    """Remove the plain white/light background: flood from the borders, keep the character."""
    im = Image.open(path).convert("RGB")
    w, h = im.size
    mask = Image.new("L", (w, h), 0)
    px = im.load(); mk = mask.load()
    bg = [px[0, 0], px[w - 1, 0], px[0, h - 1], px[w - 1, h - 1]]
    br = tuple(sum(c[i] for c in bg) // 4 for i in range(3))

    def near(p):
        return sum(abs(p[i] - br[i]) for i in range(3)) < 70

    stack = [(x, y) for x in range(0, w, 4) for y in (0, h - 1)] + [(x, y) for y in range(0, h, 4) for x in (0, w - 1)]
    seen = bytearray(w * h)
    while stack:
        x, y = stack.pop()
        i = y * w + x
        if seen[i]: continue
        seen[i] = 1
        if not near(px[x, y]): continue
        mk[x, y] = 255
        if x > 0: stack.append((x - 1, y))
        if x < w - 1: stack.append((x + 1, y))
        if y > 0: stack.append((x, y - 1))
        if y < h - 1: stack.append((x, y + 1))
    alpha = Image.eval(mask, lambda v: 255 - v).filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(1.2))
    out = im.convert("RGBA"); out.putalpha(alpha)
    bb = alpha.point(lambda v: 255 if v > 40 else 0).getbbox()
    return out.crop(bb) if bb else out


def _character(mv, c, style, i, work):
    p = os.path.join(work, f"char_{i}.png")
    if not os.path.exists(p):
        prompt = (f"{c['prompt']}, single character, full body, centered, isolated on a plain pure white background, "
                  "no ground shadow, no text, bold clean outline, sticker style")
        mv.gen_image(prompt, p, style, 768, 1024)
    return _cutout(p)


def _sticker_edge(img, color=(255, 255, 255), r=7):
    a = img.split()[3]
    edge = a.filter(ImageFilter.MaxFilter(r * 2 + 1))
    base = Image.new("RGBA", img.size, color + (0,)); base.putalpha(edge)
    sh = Image.new("RGBA", img.size, (0, 0, 0, 0)); sh.putalpha(edge.filter(ImageFilter.GaussianBlur(10)).point(lambda v: v * 0.55))
    out = Image.new("RGBA", (img.width + 30, img.height + 30), (0, 0, 0, 0))
    out.alpha_composite(sh, (18, 22)); out.alpha_composite(base, (8, 8)); out.alpha_composite(img, (8, 8))
    return out


def _text(draw, xy_box, text, font, fill, stroke, max_w):
    size = font.size
    while size > 30:
        bb = draw.textbbox((0, 0), text, font=font, stroke_width=max(4, size // 18))
        if bb[2] - bb[0] <= max_w: break
        size -= 6; font = font.font_variant(size=size)
    bb = draw.textbbox((0, 0), text, font=font, stroke_width=max(4, size // 18))
    x = xy_box[0] - (bb[2] - bb[0]) // 2
    draw.text((x, xy_box[1]), text, font=font, fill=fill, stroke_width=max(4, size // 18), stroke_fill=stroke)
    return bb[3] - bb[1]


def banner(spec, work):
    mv = _mv()
    style = spec.get("style", "cartoon")
    acc, dark = [_hex(c) for c in (spec.get("palette") or ["#FFD23F", "#111111"])[:2]]
    bgp = os.path.join(work, "bg.jpg")
    if not os.path.exists(bgp):
        mv.gen_image(spec.get("background", "colourful abstract shapes") + ", wide panorama, empty calm centre for text, no people, no text",
                     bgp, style, 1536, 864)
    bg = Image.open(bgp).convert("RGB").resize((W, int(W * 864 / 1536)), Image.LANCZOS)
    canvas = bg.crop((0, (bg.height - H) // 2, W, (bg.height - H) // 2 + H)) if bg.height >= H else bg.resize((W, H))
    canvas = canvas.convert("RGBA")
    # darken the text band a little so the name pops
    band = Image.new("RGBA", (W, H), (0, 0, 0, 0)); bd = ImageDraw.Draw(band)
    bd.rounded_rectangle((SAFE[0] + 120, SAFE[1] + 30, SAFE[2] - 120, SAFE[3] - 30), 60, fill=dark + (120,))
    canvas.alpha_composite(band.filter(ImageFilter.GaussianBlur(30)))

    slots = {"far-left": 230, "left": 560, "right": 2000, "far-right": 2330}
    for i, c in enumerate(spec.get("characters", [])[:4]):
        img = _sticker_edge(_character(mv, c, style, i, work))
        th = int(500 * float(c.get("scale", 1.0)))       # stands in the desktop band, feet just under it
        img = img.resize((int(img.width * th / img.height), th), Image.LANCZOS)
        if c.get("flip"):          # mirror so the character looks towards the name
            img = img.transpose(Image.FLIP_LEFT_RIGHT)
        cx = slots.get(c.get("side", "left"), 560)
        canvas.alpha_composite(img, (cx - img.width // 2, DESK[3] + 40 - th))

    d = ImageDraw.Draw(canvas)
    f = _font(spec.get("font", "Anton"), 210)
    cx = W // 2
    name_h = _text(d, (cx, SAFE[1] + 70), spec.get("name", "My Channel"), f, (255, 255, 255), dark, SAFE[2] - SAFE[0] - 300)
    y = SAFE[1] + 70 + name_h + 40
    if spec.get("tagline"):
        tf = _font("Montserrat", 64); t = spec["tagline"]
        while d.textbbox((0, 0), t, font=tf)[2] > SAFE[2] - SAFE[0] - 360 and tf.size > 34:
            tf = tf.font_variant(size=tf.size - 4)
        bb = d.textbbox((0, 0), t, font=tf); tw = bb[2] - bb[0]
        d.rounded_rectangle((cx - tw // 2 - 34, y - 6, cx + tw // 2 + 34, y + bb[3] + 18), 40, fill=dark + (235,))
        d.text((cx - tw // 2, y), t, font=tf, fill=acc); y += bb[3] + 40
    if spec.get("schedule"):
        sf = _font("Montserrat", 46); t = spec["schedule"]
        bb = d.textbbox((0, 0), t, font=sf); w = bb[2] - bb[0] + 60
        if y + 70 < SAFE[3]:
            d.rounded_rectangle((cx - w // 2, y, cx + w // 2, y + 70), 35, fill=acc)
            d.text((cx - (bb[2] - bb[0]) // 2, y + 8), t, font=sf, fill=dark)
    out = os.path.join(work, "banner.png")
    rgb = canvas.convert("RGB"); rgb.save(out, optimize=True)
    if os.path.getsize(out) > 6 * 1024 * 1024:
        out = os.path.join(work, "banner.jpg"); rgb.save(out, quality=90)
    pv = rgb.copy(); pd = ImageDraw.Draw(pv)
    pd.rectangle(DESK, outline=(0, 200, 255), width=6); pd.rectangle(SAFE, outline=(255, 60, 60), width=8)
    pd.text((SAFE[0] + 10, SAFE[1] + 10), "SAFE (phone)", fill=(255, 60, 60), font=_font("Montserrat", 40))
    pd.text((DESK[0] + 10, DESK[1] + 10), "DESKTOP", fill=(0, 200, 255), font=_font("Montserrat", 40))
    pv.resize((1280, 720)).save(os.path.join(work, "banner_preview.png"))
    return out


def profile(spec, work):
    mv = _mv()
    style = spec.get("style", "cartoon")
    pr = spec.get("profile", {})
    acc = _hex(pr.get("bg") or (spec.get("palette") or ["#FFD23F"])[0])
    if pr.get("prompt"):
        c = {"prompt": pr["prompt"] + ", head and shoulders, big friendly face"}
        img = _character(mv, c, style, "p", work)
    else:
        i = int(pr.get("character", 0)); chars = spec.get("characters") or [{"prompt": "friendly mascot"}]
        img = _character(mv, chars[min(i, len(chars) - 1)], style, i, work)
        img = img.crop((0, 0, img.width, int(img.height * 0.62)))      # head and shoulders
    S = 800
    cv = Image.new("RGBA", (S, S), acc + (255,))
    ring = Image.new("RGBA", (S, S), (0, 0, 0, 0)); rd = ImageDraw.Draw(ring)
    rd.ellipse((60, 60, S - 60, S - 60), fill=tuple(min(255, v + 40) for v in acc) + (255,))
    cv.alpha_composite(ring)
    img = _sticker_edge(img, r=6)
    s = min(700 / img.width, 640 / img.height)
    img = img.resize((int(img.width * s), int(img.height * s)), Image.LANCZOS)
    cv.alpha_composite(img, ((S - img.width) // 2, S - img.height - 20))
    out = os.path.join(work, "profile.png"); cv.convert("RGB").save(out)
    pv = cv.convert("RGB"); m = Image.new("L", (S, S), 0); ImageDraw.Draw(m).ellipse((0, 0, S, S), fill=255)
    circ = Image.new("RGB", (S, S), (255, 255, 255)); circ.paste(pv, (0, 0), m)
    circ.resize((400, 400)).save(os.path.join(work, "profile_preview.png"))
    return out




# ---------------------------------------------------------------- safe-zone check for ANY banner
ZONES = [("TV", (0, 0, 2560, 1440), (170, 170, 170)), ("DESKTOP", (0, 508, 2560, 931), (0, 200, 255)),
         ("TABLET", (352, 508, 2207, 931), (255, 200, 0)), ("MOBILE / SAFE", (507, 508, 2053, 931), (255, 60, 60))]


def check(path, outdir):
    """Draws YouTube's zones on a banner and makes TV / desktop / tablet / mobile mockups."""
    im = Image.open(path).convert("RGB")
    if im.size != (W, H):
        im = im.resize((W, H), Image.LANCZOS)
    f = _font("Montserrat", 44)
    ov = im.copy(); d = ImageDraw.Draw(ov, "RGBA")
    d.rectangle((0, 0, W, 508), fill=(0, 0, 0, 120)); d.rectangle((0, 931, W, H), fill=(0, 0, 0, 120))
    for name, box, col in ZONES:
        d.rectangle(box, outline=col + (255,), width=8 if name != "TV" else 4)
        lb = d.textbbox((0, 0), name, font=f); lx = box[0] + 16 if name in ("TV", "DESKTOP", "MOBILE / SAFE") else box[2] - (lb[2] - lb[0]) - 16
        ly = box[1] + 12 if name in ("TV", "DESKTOP") else box[3] - 60
        d.rectangle((lx - 8, ly - 4, lx + lb[2] - lb[0] + 8, ly + lb[3] + 8), fill=(0, 0, 0, 170)); d.text((lx, ly), name, font=f, fill=col + (255,))
    os.makedirs(outdir, exist_ok=True)
    ov.save(os.path.join(outdir, "zones.jpg"), quality=90)
    views = {}
    for name, box, _ in ZONES:
        views[name] = im.crop(box)
    # one sheet: each device the way the channel page shows it
    sheet = Image.new("RGB", (1600, 1660), (18, 18, 22)); sd = ImageDraw.Draw(sheet)
    y = 20
    for name in ("DESKTOP", "TABLET", "MOBILE / SAFE"):
        v = views[name]; w = 1560 if name == "DESKTOP" else (1300 if name == "TABLET" else 1000)
        v = v.resize((w, int(v.height * w / v.width)))
        sd.text((20, y), name.split(" /")[0], font=_font("Montserrat", 40), fill=(230, 230, 230)); y += 56
        sheet.paste(v, (20, y)); y += v.height + 34
    tv = views["TV"].resize((960, 540)); sd.text((20, y), "TV (full image)", font=_font("Montserrat", 40), fill=(230, 230, 230))
    sheet.paste(tv, (20, y + 56)); sheet = sheet.crop((0, 0, 1600, y + 56 + 540 + 20))
    sheet.save(os.path.join(outdir, "devices.jpg"), quality=90)
    # where does the content sit? bright/edgy pixels outside the safe area
    g = im.convert("L").filter(ImageFilter.FIND_EDGES).point(lambda v: 255 if v > 60 else 0)
    def busy(box):
        c = g.crop(box); return sum(c.histogram()[255:]) / (c.width * c.height)
    rep = {"size_in": Image.open(path).size, "file_mb": round(os.path.getsize(path) / 1048576, 2),
           "too_big": os.path.getsize(path) > 6 * 1048576,
           "detail_above_band": round(busy((0, 300, W, 508)), 3), "detail_below_band": round(busy((0, 931, W, 1140)), 3),
           "detail_desktop_only_sides": round((busy((0, 508, 507, 931)) + busy((2053, 508, W, 931))) / 2, 3),
           "detail_safe": round(busy(SAFE), 3),
           "zones": os.path.join(outdir, "zones.jpg"), "devices": os.path.join(outdir, "devices.jpg")}
    print(json.dumps(rep))
    return rep


def fit(path, out):
    """Finds the busy part of a banner (art + text) and shrinks it into the 1546x423 safe area,
    so desktop, tablet, mobile and TV all show the whole design. The rest becomes a soft backdrop."""
    from PIL import ImageStat
    im = Image.open(path).convert("RGB").resize((W, H), Image.LANCZOS)
    g = im.convert("L")
    rows = [y for y in range(0, H, 10) if ImageStat.Stat(g.crop((0, y, W, y + 10))).stddev[0] > 15]
    cols = [x for x in range(0, W, 10) if ImageStat.Stat(g.crop((x, 0, x + 10, H))).stddev[0] > 15]
    if not rows or not cols:
        im.save(out); return out
    box = (max(0, cols[0] - 10), max(0, rows[0] - 10), min(W, cols[-1] + 20), min(H, rows[-1] + 20))
    art = im.crop(box)
    sw, sh = SAFE[2] - SAFE[0] - 20, SAFE[3] - SAFE[1] - 16
    k = min(sw / art.width, sh / art.height)
    art = art.resize((int(art.width * k), int(art.height * k)), Image.LANCZOS)
    bg = im.resize((W // 8, H // 8)).filter(ImageFilter.GaussianBlur(6)).resize((W, H), Image.LANCZOS)
    bg = Image.blend(bg, Image.new("RGB", (W, H), (0, 0, 0)), 0.55)
    x, y = (W - art.width) // 2, SAFE[1] + (SAFE[3] - SAFE[1] - art.height) // 2
    sh_ = Image.new("L", (W, H), 0); ImageDraw.Draw(sh_).rectangle((x, y + 10, x + art.width, y + art.height + 10), fill=170)
    bg.paste((0, 0, 0), (0, 0), sh_.filter(ImageFilter.GaussianBlur(25)))
    bg.paste(art, (x, y))
    bg.save(out, quality=92) if out.lower().endswith(".jpg") else bg.save(out, optimize=True)
    return out


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print(__doc__); sys.exit(0)
    if sys.argv[1] == "check":   # check banner.png [outdir]
        check(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else os.path.join(os.path.dirname(os.path.abspath(sys.argv[2])), "banner_check"))
        sys.exit(0)
    if sys.argv[1] == "fit":     # fit banner.png [out.png]: shrink the design into the safe area, then check it
        o = sys.argv[3] if len(sys.argv) > 3 else os.path.splitext(sys.argv[2])[0] + "_fixed.png"
        fit(sys.argv[2], o); check(o, os.path.join(os.path.dirname(os.path.abspath(o)), "banner_check_fixed")); sys.exit(0)
    sp = json.load(open(sys.argv[2], encoding="utf-8"))
    work = os.path.dirname(os.path.abspath(sys.argv[2]))
    res = {}
    if sys.argv[1] in ("banner", "both"): res["banner"] = banner(sp, work)
    if sys.argv[1] in ("profile", "both"): res["profile"] = profile(sp, work)
    if "banner" in res: res["check"] = check(res["banner"], os.path.join(work, "banner_check"))
    print(json.dumps(res))
