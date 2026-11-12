#!/usr/bin/env python3
"""Mark media engine: turns a JSON storyboard into a finished MP4 on the phone.

  python3 ~/.config/opencode/media/markvideo.py setup          # once: ffmpeg, edge-tts, fonts
  python3 ~/.config/opencode/media/markvideo.py voices ur      # list voices for a language
  python3 ~/.config/opencode/media/markvideo.py build spec.json
  python3 ~/.config/opencode/media/markvideo.py check video.mp4   # black parts? (also in build's result)
  python3 ~/.config/opencode/media/markvideo.py image "prompt" out.jpg [style] [768x1344]
  python3 ~/.config/opencode/media/markvideo.py providers       # what this phone can use

Pipeline: one TTS pass for the whole narration (word timings) -> long pauses
tightened -> Ken Burns motion per scene -> transitions -> ASS captions, hook,
memes, counters -> generated beat + SFX with ducking -> 9:16 (or 16:9) MP4.
Spec format: see SPEC at the bottom of this file or run with no args.
"""
import asyncio, json, os, re, subprocess, sys, time, wave, shutil, math

HOME = os.path.expanduser("~")
ROOT = os.path.join(HOME, ".config", "opencode", "media")
HERE = os.path.dirname(os.path.abspath(__file__))
FONTS = os.path.join(ROOT, "fonts")
FONT_URLS = {
    "Anton-Regular.ttf": "https://github.com/google/fonts/raw/main/ofl/anton/Anton-Regular.ttf",
    "Montserrat.ttf": "https://github.com/google/fonts/raw/main/ofl/montserrat/Montserrat%5Bwght%5D.ttf",
}
FPS = 30
SR = 44100


def sh(cmd, **kw):
    return subprocess.run(cmd, check=True, **kw)


def log(*a):
    print("[markvideo]", *a, flush=True)


# ---------------------------------------------------------------- providers
# Images: Cloudflare Workers AI (FLUX.2 klein) when CLOUDFLARE_API_TOKEN is set,
# else Pollinations (free, no key). Voice: edge (free), or cloudflare
# (Deepgram Aura / MeloTTS) with word timings from Cloudflare Whisper.
import urllib.request, urllib.parse, urllib.error, base64, uuid

STYLES = {
    "meme": "funny meme reaction picture, exaggerated facial expression, relatable everyday situation, "
            "bright photo look, no text, no letters, no watermark",
    "cartoon": "flat 2D cartoon illustration, thick black outlines, bold flat colors, simple expressive characters, "
               "OverSimplified YouTube explainer style, clean background, no text, no letters, no watermark",
    "anime": "anime key visual, cel shading, vibrant colors, dramatic lighting, no text",
    "realistic": "cinematic photo, 35mm, dramatic lighting, high detail, no text",
    "3d": "3D Pixar-style render, soft lighting, cute stylized characters, no text",
    "comic": "comic book panel, halftone shading, bold ink lines, vivid colors, no text",
}


def cf_env():
    tok = os.environ.get("CLOUDFLARE_API_TOKEN", "")
    acc = os.environ.get("CLOUDFLARE_ACCOUNT_ID", "")
    if tok and not acc:
        try:
            d = json.load(_open("https://api.cloudflare.com/client/v4/accounts", headers={"Authorization": f"Bearer {tok}"}))
            acc = d["result"][0]["id"]
        except Exception:
            acc = ""
    return tok, acc


def _open(url, data=None, headers=None, timeout=180):
    req = urllib.request.Request(url, data=data, headers=headers or {}, method="POST" if data is not None else "GET")
    return urllib.request.urlopen(req, timeout=timeout)


def cf_run(model, body=None, raw=None, ctype="application/json", form=None):
    tok, acc = cf_env()
    if not (tok and acc):
        raise RuntimeError("Cloudflare not connected (CLOUDFLARE_API_TOKEN / CLOUDFLARE_ACCOUNT_ID)")
    url = f"https://api.cloudflare.com/client/v4/accounts/{acc}/ai/run/{model}"
    h = {"Authorization": f"Bearer {tok}"}
    if form is not None:
        b = uuid.uuid4().hex
        parts = []
        for k, v in form.items():
            parts.append(f"--{b}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n")
        data = ("".join(parts) + f"--{b}--\r\n").encode()
        h["Content-Type"] = f"multipart/form-data; boundary={b}"
    elif raw is not None:
        data = raw; h["Content-Type"] = ctype
    else:
        data = json.dumps(body).encode(); h["Content-Type"] = "application/json"
    r = _open(url, data, h)
    ct = r.headers.get("Content-Type", "")
    out = r.read()
    if "json" in ct:
        d = json.loads(out)
        if not d.get("success", True):
            raise RuntimeError(str(d.get("errors")))
        return d.get("result", d)
    return out


MEDIA_PREFS = os.path.join(HOME, ".mark", "media.json")  # Settings > Media generation


def media_prefs():
    try:
        return json.load(open(MEDIA_PREFS))
    except Exception:
        return {}


def _env(n):
    return os.environ.get(n, "")


def _aspect(w, h):
    r = w / h
    return "16:9" if r > 1.3 else "9:16" if r < 0.77 else "1:1"


def _multipart(fields):
    b = uuid.uuid4().hex
    parts = b""
    for k, v in fields.items():
        parts += f"--{b}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n".encode()
    return parts + f"--{b}--\r\n".encode(), f"multipart/form-data; boundary={b}"


def _post_json(url, body, headers, timeout=240):
    h = {"Content-Type": "application/json", "User-Agent": "MarkVideo/1.0"}
    h.update(headers)
    return json.load(_open(url, json.dumps(body).encode(), h, timeout))


def _save_img(data, out):
    if isinstance(data, str) and data.startswith("http"):
        data = _open(data, timeout=120).read()
    elif isinstance(data, str):
        data = base64.b64decode(data)
    if len(data) < 3000:
        raise RuntimeError("empty picture")
    open(out, "wb").write(data)


CF_IMAGE_MODELS = ["@cf/black-forest-labs/flux-2-klein-4b", "@cf/black-forest-labs/flux-1-schnell"]


def img_cloudflare(full, out, w, h, model=None):
    last = None
    for m in ([model] if model else []) + [x for x in CF_IMAGE_MODELS if x != model]:
        try:
            if "flux-2" in m:
                r = cf_run(m, form={"prompt": full, "width": w, "height": h})
            elif "schnell" in m:
                r = cf_run(m, {"prompt": full, "steps": 8})
            else:  # leonardo lucid-origin / phoenix
                r = cf_run(m, {"prompt": full, "width": w, "height": h})
            _save_img(r if isinstance(r, (bytes, bytearray)) else r["image"], out)
            return m
        except Exception as e:
            last = e
            log("cloudflare image failed:", m, str(e)[:120])
    raise RuntimeError(f"cloudflare: {last}")


def img_openai(full, out, w, h, model=None):
    size = "1536x1024" if w > h * 1.2 else "1024x1536" if h > w * 1.2 else "1024x1024"
    d = _post_json("https://api.openai.com/v1/images/generations",
                   {"model": model or "gpt-image-1-mini", "prompt": full, "size": size, "quality": "medium", "n": 1},
                   {"Authorization": f"Bearer {_env('OPENAI_API_KEY')}"})
    _save_img(d["data"][0].get("b64_json") or d["data"][0].get("url"), out)
    return "openai " + (model or "gpt-image-1-mini")


def img_google(full, out, w, h, model=None):
    model = model or "gemini-2.5-flash-image"
    key = _env("GEMINI_API_KEY")
    base = "https://generativelanguage.googleapis.com/v1beta/models/"
    if model.startswith("imagen"):
        d = _post_json(f"{base}{model}:predict?key={key}",
                       {"instances": [{"prompt": full}], "parameters": {"sampleCount": 1, "aspectRatio": _aspect(w, h)}}, {})
        _save_img(d["predictions"][0]["bytesBase64Encoded"], out)
    else:
        d = _post_json(f"{base}{model}:generateContent?key={key}",
                       {"contents": [{"parts": [{"text": full}]}],
                        "generationConfig": {"responseModalities": ["IMAGE"], "imageConfig": {"aspectRatio": _aspect(w, h)}}}, {})
        parts = d["candidates"][0]["content"]["parts"]
        _save_img(next(p["inlineData"]["data"] for p in parts if "inlineData" in p), out)
    return "google " + model


def img_together(full, out, w, h, model=None):
    d = _post_json("https://api.together.xyz/v1/images/generations",
                   {"model": model or "black-forest-labs/FLUX.1-schnell", "prompt": full, "width": w // 16 * 16,
                    "height": h // 16 * 16, "n": 1, "response_format": "b64_json"},
                   {"Authorization": f"Bearer {_env('TOGETHER_API_KEY')}"})
    _save_img(d["data"][0].get("b64_json") or d["data"][0].get("url"), out)
    return "together " + (model or "FLUX.1-schnell")


def img_fal(full, out, w, h, model=None):
    model = model or "fal-ai/flux/schnell"
    size = "landscape_16_9" if w > h * 1.2 else "portrait_16_9" if h > w * 1.2 else "square_hd"
    d = _post_json(f"https://fal.run/{model}", {"prompt": full, "image_size": size, "num_images": 1},
                   {"Authorization": f"Key {_env('FAL_KEY')}"})
    _save_img(d["images"][0]["url"], out)
    return "fal " + model


def img_replicate(full, out, w, h, model=None):
    model = model or "black-forest-labs/flux-schnell"
    d = _post_json(f"https://api.replicate.com/v1/models/{model}/predictions",
                   {"input": {"prompt": full, "aspect_ratio": _aspect(w, h), "output_format": "jpg"}},
                   {"Authorization": f"Bearer {_env('REPLICATE_API_TOKEN')}", "Prefer": "wait"})
    o = d.get("output")
    for _ in range(40):
        if o:
            break
        time.sleep(3)
        d = json.load(_open(d["urls"]["get"], headers={"Authorization": f"Bearer {_env('REPLICATE_API_TOKEN')}"}))
        if d.get("status") == "failed":
            raise RuntimeError(str(d.get("error"))[:120])
        o = d.get("output")
    _save_img(o[0] if isinstance(o, list) else o, out)
    return "replicate " + model


def img_stability(full, out, w, h, model=None):
    data, ct = _multipart({"prompt": full, "aspect_ratio": _aspect(w, h), "output_format": "jpeg"})
    r = _open("https://api.stability.ai/v2beta/stable-image/generate/core", data,
              {"Authorization": f"Bearer {_env('STABILITY_API_KEY')}", "Accept": "image/*", "Content-Type": ct})
    _save_img(r.read(), out)
    return "stability core"


def img_pollinations(full, out, w, h, model=None):
    url = ("https://image.pollinations.ai/prompt/" + urllib.parse.quote(full) +
           f"?width={w}&height={h}&nologo=true&seed={abs(hash(full)) % 99999}")
    last = None
    for _ in range(3):
        try:
            _save_img(_open(url, timeout=240).read(), out)
            return "pollinations"
        except Exception as e:
            last = e
            log("pollinations failed:", str(e)[:120])
    raise RuntimeError(f"pollinations: {last}")


_LOCAL = None


def img_local(full, out, w, h, model=None):
    """GPU on the render machine (Kaggle): SDXL-Lightning 4-step, ~1 MP, a few seconds a picture."""
    global _LOCAL
    import torch
    if _LOCAL is None:
        from diffusers import StableDiffusionXLPipeline, UNet2DConditionModel, EulerDiscreteScheduler
        from huggingface_hub import hf_hub_download
        from safetensors.torch import load_file
        base = "stabilityai/stable-diffusion-xl-base-1.0"
        log("loading SDXL-Lightning on the GPU (first picture only)...")
        unet = UNet2DConditionModel.from_config(base, subfolder="unet").to("cuda", torch.float16)
        unet.load_state_dict(load_file(hf_hub_download("ByteDance/SDXL-Lightning", "sdxl_lightning_4step_unet.safetensors"), device="cuda"))
        pipe = StableDiffusionXLPipeline.from_pretrained(base, unet=unet, torch_dtype=torch.float16, variant="fp16").to("cuda")
        pipe.scheduler = EulerDiscreteScheduler.from_config(pipe.scheduler.config, timestep_spacing="trailing")
        pipe.set_progress_bar_config(disable=True)
        _LOCAL = pipe
    s = math.sqrt(1024 * 1024 / max(1, w * h))
    W, H = max(512, int(w * s) // 64 * 64), max(512, int(h * s) // 64 * 64)
    img = _LOCAL(full[:900], num_inference_steps=4, guidance_scale=0, width=W, height=H).images[0]
    img.convert("RGB").save(out, quality=92)
    return "local"


IMAGE_PROVIDERS = {
    "local": (img_local, lambda: os.environ.get("MARK_LOCAL_GPU") == "1"),
    "cloudflare": (img_cloudflare, lambda: all(cf_env())),
    "google": (img_google, lambda: bool(_env("GEMINI_API_KEY"))),
    "openai": (img_openai, lambda: bool(_env("OPENAI_API_KEY"))),
    "together": (img_together, lambda: bool(_env("TOGETHER_API_KEY"))),
    "fal": (img_fal, lambda: bool(_env("FAL_KEY"))),
    "replicate": (img_replicate, lambda: bool(_env("REPLICATE_API_TOKEN"))),
    "stability": (img_stability, lambda: bool(_env("STABILITY_API_KEY"))),
    "pollinations": (img_pollinations, lambda: True),
}


def custom_providers(kind):
    """Providers added by URL in Settings > Media generation (OpenAI-compatible)."""
    return {"custom:" + c["id"]: c for c in media_prefs().get("custom", []) if c.get("kind") == kind}


def img_custom(c, full, out, w, h, model=None):
    size = "1536x1024" if w > h * 1.2 else "1024x1536" if h > w * 1.2 else "1024x1024"
    d = _post_json(c["base_url"].rstrip("/") + "/images/generations",
                   {"model": model or c.get("model") or "", "prompt": full, "size": size, "n": 1, "response_format": "b64_json"},
                   {"Authorization": f"Bearer {_env(c.get('secret', ''))}"})
    item = d["data"][0]
    _save_img(item.get("b64_json") or item.get("url"), out)
    return c.get("name", "custom")


def tts_custom(c, text, voice, out, model=None):
    v = voice if voice and "Neural" not in voice and ":" not in voice else "alloy"

    def one(chunk, p):
        r = _open(c["base_url"].rstrip("/") + "/audio/speech",
                  json.dumps({"model": model or c.get("model") or "tts-1", "voice": v, "input": chunk,
                              "response_format": "mp3"}).encode(),
                  {"Authorization": f"Bearer {_env(c.get('secret', ''))}", "Content-Type": "application/json"})
        open(p, "wb").write(r.read())
        return None
    tts_chunked(one, text, out, 3800)
    return []


def image_order(provider="auto"):
    """Spec choice first, then the Media generation pick, then any connected one."""
    pref = media_prefs().get("image") or {}
    order = []
    if provider and provider != "auto":
        name, _, model = provider.partition(":")
        order.append((name, model or None))
    if pref.get("provider"):
        order.append((pref["provider"], pref.get("model")))
    order += [(n, None) for n in IMAGE_PROVIDERS]
    seen, out = set(), []
    custom = custom_providers("image")
    for n, m in order:
        if n in custom and n not in seen:
            seen.add(n)
            out.append((n, m))
            continue
        if n in IMAGE_PROVIDERS and n not in seen:
            seen.add(n)
            try:
                if IMAGE_PROVIDERS[n][1]():
                    out.append((n, m))
            except Exception:
                pass
    return out


def gen_image(prompt, out, style="cartoon", w=768, h=1344, provider="auto"):
    """Generate one image; returns the provider used."""
    full = f"{STYLES.get(style, style)}, {prompt}" if style else prompt
    errors = []
    custom = custom_providers("image")
    for name, model in image_order(provider):
        try:
            if name in custom:
                return img_custom(custom[name], full, out, w, h, model)
            return IMAGE_PROVIDERS[name][0](full, out, w, h, model)
        except Exception as e:
            errors.append(f"{name}: {str(e)[:80]}")
            log("image provider failed:", name, str(e)[:120])
    raise RuntimeError("no image provider worked (" + "; ".join(errors)[:300] + ")")


# ---------------------------------------------------------------- voices
def _chunks(text, n):
    out, cur = [], ""
    for sent in re.split(r"(?<=[.!?\u06d4\u0964])\s+", text):
        if len(cur) + len(sent) + 1 > n and cur:
            out.append(cur); cur = sent
        else:
            cur = (cur + " " + sent).strip()
    if cur:
        out.append(cur)
    return out


def _duration(path):
    try:
        return float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                                    capture_output=True, text=True).stdout.strip())
    except Exception:
        return 0.0


def tts_chunked(one, text, out, limit):
    """Speaks long text in pieces and joins them; word times shifted per piece."""
    parts, words, t = [], [], 0.0
    for i, c in enumerate(_chunks(text, limit)):
        p = out + f".{i}.mp3"
        ws = one(c, p) or []
        words += [[a + t, b + t, w] for a, b, w in ws]
        parts.append(p); t += _duration(p)
    lst = out + ".txt"
    open(lst, "w").write("".join(f"file '{os.path.abspath(p)}'\n" for p in parts))
    sh(["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", lst, "-c:a", "libmp3lame", "-q:a", "3", out])
    return words


def tts_elevenlabs(text, voice, out, model=None):
    vid = voice if voice and "Neural" not in voice and ":" not in voice else "JBFqnCBsd6RMkjVDRZzb"

    def one(c, p):
        d = _post_json(f"https://api.elevenlabs.io/v1/text-to-speech/{vid}/with-timestamps",
                       {"text": c, "model_id": model or "eleven_multilingual_v2"},
                       {"xi-api-key": _env("ELEVENLABS_API_KEY")})
        open(p, "wb").write(base64.b64decode(d["audio_base64"]))
        al = d.get("alignment") or {}
        ch, st, en = al.get("characters", []), al.get("character_start_times_seconds", []), al.get("character_end_times_seconds", [])
        words, cur, a = [], "", None
        for k, x in enumerate(ch):
            if x.isspace():
                if cur:
                    words.append([a, en[k - 1], cur]); cur = ""
            else:
                if not cur:
                    a = st[k]
                cur += x
        if cur:
            words.append([a, en[-1], cur])
        return words
    return tts_chunked(one, text, out, 4500)


def tts_openai(text, voice, out, model=None):
    v = voice if voice and "Neural" not in voice and ":" not in voice else "onyx"

    def one(c, p):
        r = _open("https://api.openai.com/v1/audio/speech",
                  json.dumps({"model": model or "gpt-4o-mini-tts", "voice": v, "input": c, "response_format": "mp3"}).encode(),
                  {"Authorization": f"Bearer {_env('OPENAI_API_KEY')}", "Content-Type": "application/json"})
        open(p, "wb").write(r.read())
        return None
    tts_chunked(one, text, out, 3800)
    return []


def tts_google(text, voice, out, model=None):
    v = voice if voice and "Neural" not in voice and ":" not in voice else "Charon"

    def one(c, p):
        d = _post_json(f"https://generativelanguage.googleapis.com/v1beta/models/{model or 'gemini-2.5-flash-preview-tts'}"
                       f":generateContent?key={_env('GEMINI_API_KEY')}",
                       {"contents": [{"parts": [{"text": c}]}],
                        "generationConfig": {"responseModalities": ["AUDIO"],
                                             "speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": v}}}}}, {})
        pcm = base64.b64decode(d["candidates"][0]["content"]["parts"][0]["inlineData"]["data"])
        raw = p + ".pcm"
        open(raw, "wb").write(pcm)
        sh(["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", "24000", "-ac", "1", "-i", raw, p])
        return None
    tts_chunked(one, text, out, 3000)
    return []


def word_times(audio):
    """Word timings for a voice that gave none: Cloudflare Whisper, else OpenAI."""
    try:
        if all(cf_env()):
            return cf_word_times(audio)
    except Exception as e:
        log("whisper (cloudflare) failed:", str(e)[:100])
    if _env("OPENAI_API_KEY"):
        try:
            b = uuid.uuid4().hex
            data = (f"--{b}\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\nwhisper-1\r\n"
                    f"--{b}\r\nContent-Disposition: form-data; name=\"response_format\"\r\n\r\nverbose_json\r\n"
                    f"--{b}\r\nContent-Disposition: form-data; name=\"timestamp_granularities[]\"\r\n\r\nword\r\n"
                    f"--{b}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.mp3\"\r\n"
                    f"Content-Type: audio/mpeg\r\n\r\n").encode() + open(audio, "rb").read() + f"\r\n--{b}--\r\n".encode()
            d = json.load(_open("https://api.openai.com/v1/audio/transcriptions", data,
                                {"Authorization": f"Bearer {_env('OPENAI_API_KEY')}",
                                 "Content-Type": f"multipart/form-data; boundary={b}"}))
            return [[w["start"], w["end"], w["word"]] for w in d.get("words", [])]
        except Exception as e:
            log("whisper (openai) failed:", str(e)[:100])
    return []


def tts_cloudflare(text, voice, out):
    """Cloudflare TTS. voice: aura-2-en:<speaker> | aura-1:<speaker> | melotts:<lang>."""
    model, _, opt = voice.partition(":")
    if model.startswith("melotts"):
        r = cf_run("@cf/myshell-ai/melotts", {"prompt": text, "lang": opt or "en"})
        audio = base64.b64decode(r["audio"]) if isinstance(r, dict) else r
    else:
        body = {"text": text}
        if opt:
            body["speaker"] = opt
        audio = cf_run(f"@cf/deepgram/{model}", body)
    open(out, "wb").write(audio)


def cf_word_times(audio_path):
    r = cf_run("@cf/openai/whisper", raw=open(audio_path, "rb").read(), ctype="application/octet-stream")
    return [[w["start"], w["end"], w["word"]] for w in r.get("words", [])]


# ---------------------------------------------------------------- media library
# Every picture and footage clip the engine makes is kept so later videos can reuse
# it. Always on the phone (~/media-library); also in the user's Cloudflare R2 bucket
# "mark-media" when their token has "Workers R2 Storage: Edit". index.json lists
# {id, kind: image|clip, prompt, tags, file, credit, video, created}.
LIB = os.path.join(HOME, "media-library")
LIB_BUCKET = "mark-media"
_LIB_CACHE = {}


def _req(method, url, data=None, headers=None, timeout=180):
    req = urllib.request.Request(url, data=data, headers=headers or {}, method=method)
    return urllib.request.urlopen(req, timeout=timeout)


def lib_cloud(force=False):
    """(token, account) when R2 works for this token, else None. Cached for a day."""
    if "cloud" in _LIB_CACHE and not force:
        return _LIB_CACHE["cloud"]
    os.makedirs(LIB, exist_ok=True)
    mark = os.path.join(LIB, ".cloud.json")
    tok, acc = cf_env()
    res, reason = None, "Cloudflare not connected"
    if tok and acc:
        try:
            st = json.load(open(mark)) if os.path.exists(mark) and not force else {}
        except Exception:
            st = {}
        if st.get("acc") == acc and time.time() - st.get("at", 0) < 86400:
            res = (tok, acc) if st.get("ok") else None; reason = st.get("reason", "")
        else:
            h = {"Authorization": f"Bearer {tok}", "Content-Type": "application/json"}
            base = f"https://api.cloudflare.com/client/v4/accounts/{acc}/r2/buckets"
            try:
                names = [b["name"] for b in json.load(_req("GET", base, headers=h))["result"].get("buckets", [])]
                if LIB_BUCKET not in names:
                    _req("POST", base, json.dumps({"name": LIB_BUCKET}).encode(), h)
                res, reason = (tok, acc), ""
            except urllib.error.HTTPError as e:
                body = e.read().decode("utf-8", "ignore")[:300]
                reason = ("token has no R2 permission (add Account > Workers R2 Storage: Edit)" if e.code in (401, 403)
                          else "R2 is not enabled on this Cloudflare account (turn it on in the dashboard)" if "10042" in body
                          else f"R2 error {e.code}")
            except Exception as e:
                reason = f"R2 not reachable ({str(e)[:60]})"
            json.dump({"acc": acc, "ok": res is not None, "reason": reason, "at": time.time()}, open(mark, "w"))
    _LIB_CACHE["cloud"] = res; _LIB_CACHE["reason"] = reason
    return res


def _r2(method, key, data=None, ctype="application/octet-stream"):
    tok, acc = lib_cloud()
    url = f"https://api.cloudflare.com/client/v4/accounts/{acc}/r2/buckets/{LIB_BUCKET}/objects/" + urllib.parse.quote(key)
    h = {"Authorization": f"Bearer {tok}"}
    if data is not None:
        h["Content-Type"] = ctype
    return _req(method, url, data, h, timeout=300).read()


def lib_index():
    if "index" in _LIB_CACHE:
        return _LIB_CACHE["index"]
    os.makedirs(os.path.join(LIB, "files"), exist_ok=True)
    path = os.path.join(LIB, "index.json")
    try:
        idx = json.load(open(path))
    except Exception:
        idx = []
    if lib_cloud():
        try:  # merge what other phones / earlier installs saved
            have = {e["id"] for e in idx}
            idx += [e for e in json.loads(_r2("GET", "index.json")) if e.get("id") not in have]
        except Exception:
            pass
    _LIB_CACHE["index"] = idx
    return idx


def _lib_save(push=True):
    idx = lib_index()
    json.dump(idx, open(os.path.join(LIB, "index.json"), "w"), ensure_ascii=False)
    if push and lib_cloud():
        try:
            _r2("PUT", "index.json", json.dumps(idx, ensure_ascii=False).encode(), "application/json")
        except Exception as e:
            log("library: cloud index save failed", str(e)[:80])


def lib_id(kind, text):
    import hashlib
    return hashlib.sha1(f"{kind}|{text.strip().lower()}".encode()).hexdigest()[:12]


def lib_add(path, kind, text, tags="", credit="", video=""):
    """Keep a finished picture or clip; text = its prompt or footage query."""
    try:
        if not os.path.exists(path) or os.path.getsize(path) < 2000:
            return None
        eid = lib_id(kind, text)
        idx = lib_index()
        if any(e["id"] == eid for e in idx):
            return eid
        ext = os.path.splitext(path)[1] or (".mp4" if kind == "clip" else ".jpg")
        dst = os.path.join(LIB, "files", eid + ext)
        shutil.copyfile(path, dst)
        e = {"id": eid, "kind": kind, "prompt": text[:400], "tags": tags[:200], "file": eid + ext,
             "credit": credit, "video": video, "created": time.strftime("%Y-%m-%d")}
        if lib_cloud():
            try:
                _r2("PUT", "files/" + e["file"], open(dst, "rb").read(), "video/mp4" if kind == "clip" else "image/jpeg")
                e["cloud"] = True
            except Exception as ex:
                log("library: cloud upload failed", str(ex)[:80])
        idx.append(e); _lib_save(push=e.get("cloud", False))
        return eid
    except Exception as ex:
        log("library add failed:", str(ex)[:80])
        return None


def lib_get(eid, dst):
    """Copy library item [eid] to dst (downloads from R2 when not on this phone). Returns its entry."""
    e = next((x for x in lib_index() if x["id"] == eid), None)
    if not e:
        raise RuntimeError(f"library item {eid} not found")
    local = os.path.join(LIB, "files", e["file"])
    if not os.path.exists(local):
        if not lib_cloud():
            raise RuntimeError(f"library item {eid} is only in the cloud and R2 is not available")
        open(local, "wb").write(_r2("GET", "files/" + e["file"]))
    os.makedirs(os.path.dirname(os.path.abspath(dst)), exist_ok=True)
    shutil.copyfile(local, dst)
    return e


def lib_find(words, kind=None, n=12):
    q = {w for w in re.findall(r"[a-z0-9]+", words.lower()) if len(w) > 2}
    out = []
    for e in lib_index():
        if kind and e["kind"] != kind:
            continue
        t = set(re.findall(r"[a-z0-9]+", (e["prompt"] + " " + e.get("tags", "")).lower()))
        sc = len(q & t)
        if sc:
            out.append((sc, e))
    out.sort(key=lambda x: (-x[0], x[1]["created"]))
    return [dict(e, score=sc) for sc, e in out[:n]]


def lib_status():
    c = lib_cloud(force=True)
    idx = lib_index()
    return {"saved_on": "cloudflare R2 bucket mark-media + this phone" if c else "this phone only",
            "cloud": bool(c), "reason": "" if c else _LIB_CACHE.get("reason", ""),
            "items": len(idx), "images": sum(e["kind"] == "image" for e in idx), "clips": sum(e["kind"] == "clip" for e in idx)}


# ---------------------------------------------------------------- footage & memes
# Copyright-safe sources only: Pexels / Pixabay (free licence, keys PEXELS_API_KEY /
# PIXABAY_API_KEY), Wikimedia Commons (free licences, credit kept) and NASA (public
# domain). Never news channels or YouTube.
CREDITS = []
WARN = []        # problems the agent must see and fix (missing pictures, dark clips)
USED = set()     # source clips already used in this run, so scenes don't repeat one


def _json(url, headers=None):
    import time
    for i in range(3):  # Wikimedia/NASA rate-limit long runs (429); wait and retry
        try:
            return json.load(_open(url, headers=headers or {"User-Agent": "MarkVideo/1.0 (https://github.com/Aorigoon/mark-app; video tool)"}, timeout=60))
        except urllib.error.HTTPError as e:
            if e.code not in (429, 503) or i == 2:
                raise
            time.sleep(8 * (i + 1))


def luma(path, t):
    """Average brightness (0-255) of the frame at t seconds; -1 if no frame."""
    r = subprocess.run(["ffmpeg", "-v", "error", "-ss", f"{t:.2f}", "-i", path, "-frames:v", "1",
                        "-vf", "scale=32:18,format=gray", "-f", "rawvideo", "-"], capture_output=True)
    return sum(r.stdout) / len(r.stdout) if r.stdout else -1


def bright_start(path, secs=16):
    """Where the picture really starts. Many free clips open with black frames or a
    dark slate; returns the first bright second, or None when the clip is mostly dark."""
    pts = [x * 1.5 for x in range(int(secs / 1.5))]
    vals = [luma(path, t) for t in pts]
    good = [t for t, v in zip(pts, vals) if v >= 22]
    if len(good) < max(3, len(pts) // 3):
        return None
    return good[0]


UA = "MarkVideo/1.0 (https://github.com/Aorigoon/mark-app; video tool)"


def _download(url, out, start=0.0, secs=16):
    """Pull only the part we need (ffmpeg reads the remote file with range
    requests), scaled down to 720p, so a 300 MB source costs a few MB."""
    sh(["ffmpeg", "-y", "-loglevel", "error", "-user_agent", UA, "-ss", f"{start:.1f}", "-i", url, "-t", str(secs),
        "-an", "-vf", "scale=-2:'min(720,ih)'", "-c:v", "libx264", "-preset", "veryfast", "-crf", "21", out])


def _take(url, out, start=0.0):
    """Download a candidate and keep it only when it actually shows something."""
    if url in USED:
        return False
    try:
        _download(url, out, start)
    except Exception as e:
        log("download failed:", str(e)[:100]); return False
    b = bright_start(out)
    if b is None:
        log("clip is dark/black, trying the next one")
        os.remove(out); return False
    USED.add(url)
    open(out + ".start", "w").write(f"{b:.1f}")
    return True


def fetch_footage(query, out, landscape=True, source="auto"):
    """Download one clip for [query]; returns a credit line."""
    q = urllib.parse.quote(query)
    tries = []
    if os.environ.get("PEXELS_API_KEY") and source in ("auto", "pexels"):
        tries.append("pexels")
    if os.environ.get("PIXABAY_API_KEY") and source in ("auto", "pixabay"):
        tries.append("pixabay")
    tries += [x for x in ("commons", "nasa") if source in ("auto", x)]
    for src in tries:
        try:
            if src == "pexels":
                d = _json(f"https://api.pexels.com/videos/search?query={q}&per_page=8&orientation={'landscape' if landscape else 'portrait'}",
                          {"Authorization": os.environ["PEXELS_API_KEY"], "User-Agent": "MarkVideo/1.0"})
                for v in d.get("videos", []):
                    fs = sorted([f for f in v["video_files"] if f.get("height")], key=lambda f: abs(min(f["width"], f["height"]) - 1080))
                    if fs and _take(fs[0]["link"], out):
                        return f"{v['user']['name']} / Pexels"
            elif src == "pixabay":
                d = _json(f"https://pixabay.com/api/videos/?key={os.environ['PIXABAY_API_KEY']}&q={q}&per_page=8")
                for v in d.get("hits", []):
                    f = v["videos"].get("large") or v["videos"].get("medium")
                    if f and f.get("url") and _take(f["url"], out):
                        return f"{v.get('user', 'Pixabay')} / Pixabay"
            elif src == "commons":
                d = _json("https://commons.wikimedia.org/w/api.php?action=query&format=json&generator=search&gsrnamespace=6"
                          f"&gsrlimit=8&gsrsearch={urllib.parse.quote('filetype:video ' + query)}"
                          "&prop=videoinfo&viprop=url|size|extmetadata|derivatives")
                pages = sorted(d.get("query", {}).get("pages", {}).values(), key=lambda p: p.get("index", 99))
                need = [w.lower() for w in re.findall(r"\w{4,}", query)]
                for pg in pages:
                    vi = (pg.get("videoinfo") or [{}])[0]
                    dur = float(vi.get("duration") or 0)
                    title = pg["title"].lower()
                    if (dur and dur < 3) or (need and not any(w in title for w in need)):
                        continue  # too short, or not about the query
                    ders = [x for x in vi.get("derivatives", []) if x.get("height") and x["height"] <= 720 and "original" not in x.get("src", "")]
                    ders.sort(key=lambda x: -x["height"])
                    url = ders[0]["src"] if ders else vi.get("url")
                    if not url:
                        continue
                    if not _take(url, out, min(dur * 0.15, 20) if dur > 30 else 0):
                        continue
                    m = vi.get("extmetadata", {})
                    art = re.sub("<[^>]+>", "", m.get("Artist", {}).get("value", "")).strip()[:60] or "Wikimedia Commons"
                    lic = m.get("LicenseShortName", {}).get("value", "")
                    return f"{pg['title'][5:]}: {art}, {lic} (Wikimedia Commons)"
            elif src == "nasa":
                d = _json(f"https://images-api.nasa.gov/search?q={q}&media_type=video")
                need = [w.lower() for w in re.findall(r"\w{4,}", query)]
                for it in d.get("collection", {}).get("items", [])[:8]:
                    if need and not any(w in (it["data"][0].get("title", "") + " " + it["data"][0].get("description", "")).lower() for w in need):
                        continue
                    files = _json(it["href"])
                    mp4 = [u for u in files if u.endswith(".mp4") and ("~medium" in u or "~small" in u)] or [u for u in files if u.endswith(".mp4")]
                    if mp4 and _take(mp4[0].replace("http://", "https://").replace(" ", "%20"), out):
                        return f"{it['data'][0].get('title', 'NASA')} (NASA, public domain)"
        except Exception as e:
            log(f"footage {src} failed:", str(e)[:120])
    raise RuntimeError(f"no free footage found for '{query}'")


def footage_clip(src, dur, W, H, out, start=0.0):
    vf = (f"scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H},fps={FPS},"
          "eq=saturation=1.08:contrast=1.04,vignette=PI/6,format=yuv420p")
    sh(["ffmpeg", "-y", "-loglevel", "error", "-ss", f"{start:.2f}", "-stream_loop", "-1", "-i", src, "-t", f"{dur:.3f}",
        "-an", "-vf", vf, "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", out])


# Look-alike remakes of famous meme formats: same layout, pose and mood so the viewer
# recognises the joke, but newly drawn generic people (never the original person or
# photo). meme.template picks one; meme.prompt adds details.
MEME_TEMPLATES = {
    "distracted-boyfriend": "street photo, a young man walking with his girlfriend turns his head back to stare at another woman passing by, girlfriend glares at him in shock and disgust, three generic people, candid stock-photo look",
    "two-buttons": "cartoon of a sweating nervous man in a suit wiping his forehead, above him a control panel with two big red buttons, comic style",
    "this-is-fine": "cartoon dog wearing a little hat sitting calmly at a table with a coffee mug while the whole room around him is on fire, simple flat comic style",
    "surprised-pikachu": "cartoon yellow electric mouse creature with mouth wide open in shock, simple anime style, plain background",
    "hide-the-pain": "close-up portrait of an elderly man with white hair smiling politely in front of a laptop, but his eyes show hidden pain, stock-photo look",
    "success-kid": "toddler on a beach clenching a fist full of sand with a determined proud face, close-up",
    "roll-safe": "young man in a car park tapping his temple with one finger and grinning knowingly",
    "disaster-girl": "little girl smiling slyly at the camera while a house burns in the background",
    "change-my-mind": "man sitting at a small outdoor table on a college campus with a coffee mug and a sign taped to the table, smug face",
    "bernie-mittens": "an elderly man in a brown winter coat and big knitted mittens sitting alone on a folding chair with crossed arms",
    "uno-draw-25": "a hand holding an UNO card that says do it or draw 25, and a cartoon man holding a huge pile of cards",
    "sad-pablo": "a lonely man with a beard sitting sadly in an empty big house, waiting, three-panel melancholic scenes",
    "think-about-it": "a desi uncle tapping his head with a knowing smile, wearing a shalwar kameez, bright photo",
}


# Multi-panel formats: each panel is drawn on its own (same character every time) and
# laid out like the original. meme.texts gives one line per panel.
MEME_PANELS = {
    "drake-yes-no": ("rows-text", "a young man with short black hair and a trimmed beard in a bright orange puffer jacket, plain yellow background",
                     ["turning his face away in disgust, one hand raised to block", "smiling happily and pointing forward in approval"]),
    "expanding-brain": ("rows-text", "glowing human brain illustration on a dark background",
                        ["a small dull grey brain", "a normal pink brain with a soft glow", "a bright glowing brain with light rays",
                         "a huge cosmic brain radiating galaxies and white light"]),
    "panik-kalm": ("rows-text", "simple flat cartoon of a bald round-headed meme man, white background",
                   ["panicking, eyes wide, sweating", "calm and relaxed, eyes half closed, smiling", "panicking again, screaming"]),
    "woman-yelling-at-cat": ("cols", "",
                             ["an upset blonde woman pointing and yelling angrily while a friend holds her back, reality-show still",
                              "a confused white cat sitting at a dinner table behind a plate of salad, making a sour face"]),
    "monkey-puppet": ("cols", "a brown puppet monkey toy on a sofa, TV still",
                      ["looking sideways awkwardly", "looking away nervously, eyes darting"]),
    "spiderman-pointing": ("cols", "cartoon superhero in a red and blue suit in a warehouse, 1960s cartoon style",
                           ["pointing to the right accusingly", "an identical superhero pointing to the left accusingly"]),
    "gru-plan": ("grid", "cartoon of a tall bald villain in a dark grey scarf standing next to a flip chart, 3D animated movie style",
                 ["proudly presenting step one on the flip chart", "presenting step two on the flip chart, confident",
                  "presenting step three on the flip chart, pleased", "staring at the flip chart confused and worried"]),
}


def meme_panels(key, extra, texts, img_dir, tag, provider="auto"):
    """Draw each panel of a multi-panel meme and lay them out; returns the image path."""
    from PIL import Image, ImageDraw, ImageFont
    layout, char, panels = MEME_PANELS[key]
    pics = []
    for k, pose in enumerate(panels):
        pth = os.path.join(img_dir, f"{tag}_p{k + 1}.jpg")
        if not os.path.exists(pth):
            pr = ", ".join(x for x in (char, pose, extra, "newly drawn generic person, not a real person, no text") if x)
            try:
                lib_get(lib_id("image", "panel|" + pr), pth)
            except Exception:
                gen_image(pr, pth, "meme" if "cartoon" not in char else "", 768, 768, provider)
                lib_add(pth, "image", "panel|" + pr, key)
        pics.append(Image.open(pth).convert("RGB"))
    texts = list(texts or []) + [""] * len(pics)
    f = ImageFont.truetype(os.path.join(FONTS, "Montserrat.ttf"), 46)
    try:
        f.set_variation_by_axes([800])
    except Exception:
        pass

    def write(d, box, text):
        x0, y0, x1, y1 = box
        words, ls, cur = text.split(), [], ""
        for w in words:
            t = (cur + " " + w).strip()
            if d.textlength(t, font=f) <= (x1 - x0) * 0.88 or not cur:
                cur = t
            else:
                ls.append(cur); cur = w
        ls += [cur] if cur else []
        lh = 56; y = (y0 + y1) / 2 - lh * len(ls) / 2
        for ln in ls:
            d.text(((x0 + x1) / 2, y), ln, font=f, fill="black", anchor="ma"); y += lh

    S = 540
    if layout == "rows-text":
        out = Image.new("RGB", (S * 2, S * len(pics)), "white"); d = ImageDraw.Draw(out)
        for k, im in enumerate(pics):
            out.paste(im.resize((S, S)), (0, k * S)); write(d, (S, k * S, 2 * S, (k + 1) * S), texts[k])
            if k: d.line([(0, k * S), (2 * S, k * S)], fill="black", width=4)
    elif layout == "cols":
        band = 170
        out = Image.new("RGB", (S * len(pics), S + band), "white"); d = ImageDraw.Draw(out)
        for k, im in enumerate(pics):
            out.paste(im.resize((S, S)), (k * S, band)); write(d, (k * S, 0, (k + 1) * S, band), texts[k])
    else:  # grid 2x2, caption under each
        band = 130
        out = Image.new("RGB", (S * 2, (S + band) * 2), "white"); d = ImageDraw.Draw(out)
        for k, im in enumerate(pics[:4]):
            x, y = (k % 2) * S, (k // 2) * (S + band)
            out.paste(im.resize((S, S)), (x, y)); write(d, (x, y + S, x + S, y + S + band), texts[k])
    dst = os.path.join(img_dir, f"{tag}.jpg")
    out.save(dst, quality=92)
    return dst


def meme_card(img, out, top="", bottom="", fmt="caption", W=1080, H=1920, fit=False):
    """Turn a picture into a meme: 'caption' = desi meme-page card (white band with
    black text above the picture), 'classic' = white Impact-style text on the picture."""
    from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageEnhance
    im = Image.open(img).convert("RGB")
    font_path = os.path.join(FONTS, "Anton-Regular.ttf")

    def wrap(d, text, f, maxw):
        lines_, cur = [], ""
        for w in text.split():
            t = (cur + " " + w).strip()
            if d.textlength(t, font=f) <= maxw or not cur:
                cur = t
            else:
                lines_.append(cur); cur = w
        return lines_ + ([cur] if cur else [])

    if fmt == "classic":
        d = ImageDraw.Draw(im); w, h = im.size
        f = ImageFont.truetype(font_path, int(w * 0.09))
        for text, top_side in ((top, True), (bottom, False)):
            if not text:
                continue
            ls = wrap(d, text.upper(), f, w * 0.92)
            lh = f.size * 1.08
            y = h * 0.03 if top_side else h * 0.97 - lh * len(ls)
            for ln in ls:
                d.text((w / 2, y), ln, font=f, fill="white", anchor="ma", stroke_width=max(3, f.size // 14), stroke_fill="black"); y += lh
        # fit the whole meme (text included) on a blurred copy so no crop cuts the text
        fh = int(H * 0.72); fw = int(w * fh / h)
        if fw > W * 0.92:
            fw = int(W * 0.92); fh = int(h * fw / w)
        bg = ImageEnhance.Brightness(im.resize((W, H)).filter(ImageFilter.GaussianBlur(30))).enhance(0.45)
        bg.paste(im.resize((fw, fh)), ((W - fw) // 2, max(10, int(H * 0.76 - fh) // 2)))  # leave room for captions
        bg.save(out); return
    cw = int(min(W, H) * (0.92 if H > W else 0.80))
    pic = im.resize((cw, int(im.size[1] * cw / im.size[0])))
    maxph = int(H * (0.50 if H > W else 0.52))
    if pic.size[1] > maxph and fit:  # panel memes: shrink, never cut a panel or its text
        cw = int(cw * maxph / pic.size[1]); pic = im.resize((cw, maxph))
    elif pic.size[1] > maxph:
        off = (pic.size[1] - maxph) // 2; pic = pic.crop((0, off, cw, off + maxph))
    mpath = os.path.join(FONTS, "Montserrat.ttf")
    f = ImageFont.truetype(mpath if os.path.exists(mpath) else font_path, int(cw * 0.05))
    try:
        f.set_variation_by_name("Bold")
    except Exception:
        pass
    tmp = ImageDraw.Draw(Image.new("RGB", (10, 10)))
    pad = int(cw * 0.04)
    ls = wrap(tmp, top, f, cw - 2 * pad) if top else []
    lh = int(f.size * 1.3)
    bl = wrap(tmp, bottom, f, cw - 2 * pad) if bottom else []
    top_pad = pad if ls else 0
    card = Image.new("RGB", (cw, top_pad + lh * len(ls) + (pad // 2 if ls else 0) + pic.size[1] + (pad // 2 + lh * len(bl) + pad // 2 if bl else 0)), "white")
    d = ImageDraw.Draw(card); y = top_pad
    for ln in ls:
        d.text((pad, y), ln, font=f, fill=(15, 15, 15)); y += lh
    y += pad // 2 if ls else 0
    card.paste(pic, (0, y)); y += pic.size[1] + pad // 2
    for ln in bl:
        d.text((cw / 2, y), ln, font=f, fill=(15, 15, 15), anchor="ma"); y += lh
    bg = ImageEnhance.Brightness(im.resize((W, H)).filter(ImageFilter.GaussianBlur(30))).enhance(0.45)
    bg.paste(card, ((W - cw) // 2, max(10, int(H * 0.76 - card.size[1]) // 2)))  # captions sit below
    bg.save(out)


# ---------------------------------------------------------------- setup
def setup():
    if not shutil.which("ffmpeg"):
        log("installing ffmpeg (apt)...")
        sh("DEBIAN_FRONTEND=noninteractive apt-get update -y >/dev/null && "
           "DEBIAN_FRONTEND=noninteractive apt-get install -y ffmpeg >/dev/null", shell=True)
    need = []
    for mod, pkg in (("edge_tts", "edge-tts"), ("numpy", "numpy"), ("PIL", "pillow")):
        try:
            __import__(mod)
        except ImportError:
            need.append(pkg)
    if need:
        log("pip install", *need)
        r = subprocess.run([sys.executable, "-m", "pip", "install", "-q", *need])
        if r.returncode:
            sh([sys.executable, "-m", "pip", "install", "-q", "--break-system-packages", *need])
    os.makedirs(FONTS, exist_ok=True)
    for name, url in FONT_URLS.items():
        p = os.path.join(FONTS, name)
        if not os.path.exists(p) or os.path.getsize(p) < 10000:
            log("font", name)
            sh(["curl", "-sL", "-o", p, url])
    log("ready")


async def _voices(lang):
    import edge_tts
    for v in await edge_tts.list_voices():
        if v["Locale"].lower().startswith(lang.lower()):
            print(v["ShortName"], v["Gender"])


# ---------------------------------------------------------------- voice
PUNCT = re.compile(r"^[\W_]+$", re.U)


async def _tts(text, voice, rate, out):
    import edge_tts
    words = []
    c = edge_tts.Communicate(text, voice, rate=rate, boundary="WordBoundary")
    with open(out, "wb") as f:
        async for ch in c.stream():
            if ch["type"] == "audio":
                f.write(ch["data"])
            elif ch["type"] == "WordBoundary":
                words.append([ch["offset"] / 1e7, (ch["offset"] + ch["duration"]) / 1e7, ch["text"]])
    return words


def read_wav(p):
    import numpy as np
    with wave.open(p) as w:
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype("float32") / 32768
    return x


def write_wav(p, x, sr=SR, ch=1):
    import numpy as np
    x = np.clip(x, -1, 1)
    with wave.open(p, "wb") as w:
        w.setnchannels(ch); w.setsampwidth(2); w.setframerate(sr)
        w.writeframes((x * 32767).astype(np.int16).tobytes())


def _pref_tts():
    """Voice provider picked in Settings > Media generation (edge if none)."""
    v = media_prefs().get("voice") or {}
    p = v.get("provider") or "edge"
    if p.startswith("custom:"):
        return p  # "custom:<id>" -> tts "custom", model "<id>"
    if p == "cloudflare":
        return "cloudflare"
    return f"{p}:{v['model']}" if v.get("model") and p in ("elevenlabs", "openai", "google") else p


def narrate(lines, voice, rate, work, max_gap, sentence_gap, tts="edge"):
    """One TTS pass for every line; returns (wav path, total, per-line [start,end], words, ranges)."""
    import numpy as np
    text = " ".join(l["say"].strip() for l in lines)
    mp3 = os.path.join(work, "voice.mp3")
    tts, _, tmodel = (tts or "edge").partition(":")
    if tts == "cloudflare":
        tts_cloudflare(text, voice, mp3)
        words = cf_word_times(mp3)
    elif tts == "custom" and ("custom:" + tmodel.split(":")[0]) in custom_providers("voice"):
        c = custom_providers("voice")["custom:" + tmodel.split(":")[0]]
        try:
            tts_custom(c, text, voice, mp3, None)
            words = word_times(mp3)
        except Exception as e:
            log(f"custom voice failed ({str(e)[:100]}), using the free edge voice")
            WARN.append(f"custom voice {c.get('name')} failed ({str(e)[:60]}), used the free edge voice")
            words = asyncio.run(_tts(text, voice if "Neural" in (voice or "") else "en-US-GuyNeural", rate, mp3))
    elif tts in ("elevenlabs", "openai", "google"):
        try:
            words = {"elevenlabs": tts_elevenlabs, "openai": tts_openai, "google": tts_google}[tts](text, voice, mp3, tmodel or None)
            if not words:
                words = word_times(mp3)
        except Exception as e:
            log(f"{tts} voice failed ({str(e)[:100]}), using the free edge voice")
            WARN.append(f"{tts} voice failed ({str(e)[:60]}), used the free edge voice")
            words = asyncio.run(_tts(text, voice if "Neural" in (voice or "") else "en-US-GuyNeural", rate, mp3))
    else:
        words = asyncio.run(_tts(text, voice, rate, mp3))
    raw = os.path.join(work, "voice_raw.wav")
    sh(["ffmpeg", "-y", "-loglevel", "error", "-i", mp3, "-ac", "1", "-ar", str(SR), raw])
    x = read_wav(raw)
    # Which word ends a line (a line's spoken tokens minus pure punctuation).
    counts = [len([t for t in l["say"].split() if not PUNCT.match(t)]) for l in lines]
    # Word ranges per line: exact when the counts match, else proportional.
    ranges = []
    if words:
        if sum(counts) != len(words):
            log(f"word count {sum(counts)} vs {len(words)} spoken, mapping lines proportionally")
        tot = max(1, sum(counts)); acc = 0
        for c in counts:
            a = round(acc * len(words) / tot); acc += c
            b = round(acc * len(words) / tot)
            ranges.append((a, max(a + 1, b) if a < len(words) else a))
    ok = bool(words)
    ends = {b - 1 for a, b in ranges}
    segs, t_out, new_words = [], 0.0, []
    prev_end = 0.0
    lead = min(words[0][0], 0.12) if words else 0
    cursor = max(0.0, words[0][0] - lead) if words else 0
    for i, (a, b, w) in enumerate(words):
        gap_cap = sentence_gap if (i - 1) in ends else max_gap
        if i > 0:
            gap = a - prev_end
            keep = min(gap, gap_cap)
            # keep the start of the gap (natural decay), drop the rest
            segs.append((prev_end, prev_end + keep))
            t_out += keep
        else:
            segs.append((cursor, a)); t_out += a - cursor
        segs.append((a, b))
        new_words.append([t_out, t_out + (b - a), w])
        t_out += b - a
        prev_end = b
    segs.append((prev_end, min(len(x) / SR, prev_end + 0.35)))
    parts = []
    fade = int(0.006 * SR)
    for a, b in segs:
        s = x[int(a * SR):int(b * SR)].copy()
        if len(s) > 2 * fade:
            s[:fade] *= np.linspace(0, 1, fade); s[-fade:] *= np.linspace(1, 0, fade)
        parts.append(s)
    y = np.concatenate(parts) if parts else x
    out = os.path.join(work, "voice.wav")
    write_wav(out, y)
    total = len(y) / SR
    spans = []
    if ok:
        for a, b in ranges:
            ws = new_words[a:b]
            spans.append([ws[0][0], ws[-1][1]] if ws else [spans[-1][1] if spans else 0, spans[-1][1] if spans else 0])
    else:
        L = [len(l["say"]) for l in lines]; acc = 0
        for n in L:
            a = total * acc / sum(L); acc += n; spans.append([a, total * acc / sum(L)])
    return out, total, spans, new_words if ok else [], ranges


# ---------------------------------------------------------------- images
def prep_image(src, dst, W, H, title=""):
    from PIL import Image, ImageDraw, ImageFont
    if src and os.path.exists(src):
        im = Image.open(src).convert("RGB")
        # drop flat letterbox bands (common in generated portraits)
        im = trim_bands(im)
    else:
        im = Image.new("RGB", (W, H))
        d = ImageDraw.Draw(im)
        for yy in range(H):
            c = int(25 + 40 * yy / H)
            d.line([(0, yy), (W, yy)], fill=(c, 18, 40 + c // 2))
        try:
            f = ImageFont.truetype(os.path.join(FONTS, "Anton-Regular.ttf"), int(W * 0.09))
            d.text((W / 2, H * 0.38), title.upper()[:28], font=f, fill=(255, 225, 0), anchor="mm")
        except Exception:
            pass
    w, h = im.size
    if w / h > W / H:
        nw = int(h * W / H); im = im.crop(((w - nw) // 2, 0, (w - nw) // 2 + nw, h))
    else:
        nh = int(w * H / W); im = im.crop((0, (h - nh) // 2, w, (h - nh) // 2 + nh))
    im = im.resize((W * 2, H * 2), Image.LANCZOS)
    im.save(dst)


def trim_bands(im):
    import numpy as np
    a = np.asarray(im.convert("L"), dtype="float32")
    rows = a.std(axis=1)
    h = len(rows)
    bottom = h
    while bottom > h * 0.6 and rows[bottom - 1] < 4:
        bottom -= 1
    top = 0
    while top < h * 0.3 and rows[top] < 4:
        top += 1
    return im.crop((0, top, im.size[0], bottom)) if (bottom - top) < h - 8 else im


def scene_clip(img, dur, move, W, H, out):
    n = max(2, int(round(dur * FPS)))
    if move == "out":
        z = f"1.2-0.2*on/{n}"; x = "iw/2-(iw/zoom/2)"; y = "ih/2-(ih/zoom/2)"
    elif move == "panr":
        z = "1.16"; x = f"(iw-iw/zoom)*on/{n}"; y = "ih/2-(ih/zoom/2)"
    elif move == "panl":
        z = "1.16"; x = f"(iw-iw/zoom)*(1-on/{n})"; y = "ih/2-(ih/zoom/2)"
    elif move == "up":
        z = "1.16"; x = "iw/2-(iw/zoom/2)"; y = f"(ih-ih/zoom)*(1-on/{n})"
    elif move == "punch":
        z = f"if(lt(on,8),1.32-0.04*on,1.0+0.12*on/{n})"; x = "iw/2-(iw/zoom/2)"; y = "ih/2-(ih/zoom/2)"
    else:
        z = f"1.0+0.2*on/{n}"; x = "iw/2-(iw/zoom/2)"; y = "ih/2-(ih/zoom/2)"
    vf = (f"zoompan=z='{z}':x='{x}':y='{y}':d={n}:s={W}x{H}:fps={FPS},"
          "eq=saturation=1.12:contrast=1.05,vignette=PI/5,format=yuv420p")
    sh(["ffmpeg", "-y", "-loglevel", "error", "-loop", "1", "-i", img, "-vf", vf,
        "-frames:v", str(n), "-c:v", "libx264", "-preset", "veryfast", "-crf", "19", out])


# Meme-style effects on any scene: "fx": ["shake", "deepfry", "boom"].
FX = {
    "shake": "crop=iw-48:ih-48:x='24+20*sin(t*41)':y='24+20*cos(t*33)',scale={W}:{H}",
    "deepfry": "eq=contrast=1.7:saturation=2.8:brightness=0.04,unsharp=5:5:1.8,noise=alls=9:allf=t",
    "bw": "hue=s=0,eq=contrast=1.18",
    "sad": "hue=s=0.12,eq=brightness=-0.07:contrast=1.05,vignette=PI/3.2",
    "red": "colorbalance=rs=0.55:gs=-0.25:bs=-0.25,eq=saturation=1.4:contrast=1.15",
    "glitch": "rgbashift=rh=9:bh=-9:gv=4,noise=alls=7:allf=t",
    "zoom": "scale=w='{W}*(1+0.25*min(t*5\\,1))':h=-2:eval=frame,crop={W}:{H}",
    "flash": "fade=t=in:st=0:d=0.22:color=white",
}
FX_SOUND = {"boom", "bruh", "ding"}


def apply_fx(clip, fx, W, H):
    """Runs the scene clip through the named effects (unknown names ignored)."""
    chain = [FX[f].replace("{W}", str(W)).replace("{H}", str(H)) for f in fx if f in FX]
    if not chain:
        return
    tmp = clip + ".fx.mp4"
    try:
        sh(["ffmpeg", "-y", "-loglevel", "error", "-i", clip, "-vf", ",".join(chain) + ",format=yuv420p",
            "-c:v", "libx264", "-preset", "veryfast", "-crf", "22", "-an", tmp])
        shutil.move(tmp, clip)
    except Exception as e:
        WARN.append(f"effect {fx} failed ({str(e)[:60]})")


# ---------------------------------------------------------------- captions
def ts(t):
    t = max(0, t); return f"{int(t // 3600)}:{int(t % 3600 // 60):02d}:{t % 60:05.2f}"


def ass_header(W, H, style):
    s = min(W, H) / 1080
    cap = {"pop": (104, 7, 4), "karaoke": (92, 6, 3), "minimal": (70, 3, 2)}.get(style, (104, 7, 4))
    capv = int(H * 0.27)
    return f"""[Script Info]
ScriptType: v4.00+
PlayResX: {W}
PlayResY: {H}
WrapStyle: 0

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Cap,Anton,{int(cap[0]*s)},&H00FFFFFF,&H0000E1FF,&H00000000,&H96000000,0,0,0,0,100,100,1,0,1,{cap[1]},{cap[2]},2,{int(60*s)},{int(60*s)},{capv},1
Style: Hook,Anton,{int(172*s)},&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,2,0,1,{int(11*s)},{int(6*s)},5,{int(40*s)},{int(40*s)},0,1
Style: Meme,Anton,{int(92*s)},&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,1,0,1,{int(8*s)},0,8,{int(50*s)},{int(50*s)},{int(H*0.16)},1
Style: Box,Anton,{int(78*s)},&H00FFFFFF,&H00FFFFFF,&H002B2BD9,&H002B2BD9,0,0,0,0,100,100,2,0,3,{int(18*s)},0,8,{int(60*s)},{int(60*s)},{int(H*0.13)},1
Style: Big,Anton,{int(190*s)},&H0000E1FF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,2,0,1,{int(10*s)},{int(6*s)},5,{int(40*s)},{int(40*s)},0,1
Style: Small,Montserrat,{int(46*s)},&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,1,0,0,0,100,100,2,0,1,{int(4*s)},{int(2*s)},8,{int(60*s)},{int(60*s)},{int(H*0.06)},1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""


def hl(word, keys):
    bare = re.sub(r"[^\w,.%€$£₹]+", "", word, flags=re.U).strip(".,").lower()
    hit = bare and (bare in keys or re.fullmatch(r"[\d][\d,.]*%?", bare))
    return ("{\\c&H0000E1FF&}" + word.upper() + "{\\c&H00FFFFFF&}") if hit else word.upper()


POP = r"{\fscx72\fscy72\t(0,90,\fscx108\fscy108)\t(90,160,\fscx100\fscy100)}"


def caption_tokens(lines, spans, words, ranges):
    """Per line: [(t0, t1, text)] tokens to show. Spoken words keep their exact
    timing; a separate caption (e.g. Roman Urdu) is spread over the line."""
    out = []
    for li, l in enumerate(lines):
        a, b = spans[li]
        cap = (l.get("caption") or "").strip()
        lw = words[ranges[li][0]:ranges[li][1]] if words and li < len(ranges) else []
        if not cap and lw:
            toks = [(w[0], w[1], w[2].strip()) for w in lw if w[2].strip()]
        else:
            cw = (cap or l["say"]).split()
            tot = sum(len(w) + 2 for w in cw) or 1
            t = a; span = max(0.3, b - a); toks = []
            for w in cw:
                d = span * (len(w) + 2) / tot
                toks.append((t, t + d, w)); t += d
        out.append(toks)
    return out


def chunk(toks, max_words=3, max_chars=18):
    groups, cur = [], []
    for t in toks:
        cur.append(t)
        n = sum(len(x[2]) for x in cur) + len(cur) - 1
        if len(cur) >= max_words or n >= max_chars or re.search(r"[.!?:,…]$", t[2]):
            groups.append(cur); cur = []
    if cur:
        groups.append(cur)
    return groups


_FONT_CACHE = {}


def text_width(text, size):
    """Width in ASS pixels of Anton text at ASS font size [size]."""
    from PIL import ImageFont
    path = os.path.join(FONTS, "Anton-Regular.ttf")
    if path not in _FONT_CACHE:
        f = ImageFont.truetype(path, 200)
        asc, desc = f.getmetrics()
        _FONT_CACHE[path] = (f, 200 / (asc + desc))
    f, ratio = _FONT_CACHE[path]
    return f.getlength(text) * ratio * size / 200


def rrect(w, h, r):
    r = min(r, h / 2, w / 2)
    return (f"m {r:.0f} 0 l {w - r:.0f} 0 b {w:.0f} 0 {w:.0f} 0 {w:.0f} {r:.0f} l {w:.0f} {h - r:.0f} "
            f"b {w:.0f} {h:.0f} {w:.0f} {h:.0f} {w - r:.0f} {h:.0f} l {r:.0f} {h:.0f} b 0 {h:.0f} 0 {h:.0f} 0 {h - r:.0f} "
            f"l 0 {r:.0f} b 0 0 0 0 {r:.0f} 0")


ACCENTS = ["&H0000E1FF&", "&H0088FF39&", "&H00A34FFF&", "&H00FFC12E&"]  # yellow, green, pink, cyan (BGR)


def ae_events(groups, keys, W, H, ev, pops):
    """After Effects-style word captions: each group slides up and pops in, the
    word being spoken sits on a rounded colour box and bounces; keywords glow."""
    s = min(W, H) / 1080
    base = 96 * s * (1.25 if W > H else 1)
    cy = H * (0.70 if H > W else 0.82)
    for gi, (g, gend) in enumerate(groups):
        acc = ACCENTS[gi % len(ACCENTS)]
        words = [w[2].upper() for w in g]
        size = base
        gap = 0.26 * size
        total = sum(text_width(w, size) for w in words) + gap * (len(words) - 1)
        if total > W * 0.86:
            size *= W * 0.86 / total; gap = 0.26 * size
            total = sum(text_width(w, size) for w in words) + gap * (len(words) - 1)
        xs, x = [], W / 2 - total / 2
        for w in words:
            ww = text_width(w, size); xs.append((x + ww / 2, ww)); x += ww + gap
        for k, (t0, t1, _) in enumerate(g):
            a = t0
            b = g[k + 1][0] if k + 1 < len(g) else gend
            if b - a < 0.04:
                continue
            first = k == 0
            for j, w in enumerate(words):
                cx, ww = xs[j]
                bare = re.sub(r"[^\w%€$£₹]+", "", w, flags=re.U).lower()
                kw = bare in keys or re.fullmatch(r"\d[\d,.]*%?", bare or "x")
                move = rf"\move({cx:.0f},{cy + 26 * s:.0f},{cx:.0f},{cy:.0f},0,140)" if first else rf"\pos({cx:.0f},{cy:.0f})"
                enter = r"\fad(90,0)\fscx80\fscy80\t(0,140,\fscx100\fscy100)" if first else ""
                if j == k:
                    bw, bh = ww + 0.36 * size, size * 1.12
                    bx, by = cx - bw / 2, cy - bh / 2
                    bmove = rf"\move({bx:.0f},{by + 26 * s:.0f},{bx:.0f},{by:.0f},0,140)" if first else rf"\pos({bx:.0f},{by:.0f})"
                    ev.append((2, a, b, "Cap", rf"{{\an7{bmove}\bord0\shad{4 * s:.0f}\4c&H000000&\1c{acc}\fscx92\fscy92\t(0,90,\fscx104\fscy104)\t(90,170,\fscx100\fscy100)\p1}}{rrect(bw, bh, 22 * s)}"))
                    ev.append((3, a, b, "Cap", rf"{{\an5{move}\fs{size:.0f}\fsp0\bord0\shad0\1c&H00101010&\fscx92\fscy92\t(0,90,\fscx112\fscy112)\t(90,170,\fscx106\fscy106)}}{w}"))
                else:
                    col = r"\1c&H0000E1FF&\blur1" if kw else r"\1c&H00FFFFFF&"
                    ev.append((3, a, b, "Cap", rf"{{\an5{move}\fs{size:.0f}\fsp0{col}{enter}}}{w}"))
            pops.append(a) if first else None


def caption_events(lines, spans, words, ranges, keys, style, ev, pops, W=1080, H=1920):
    per_line = caption_tokens(lines, spans, words, ranges)
    if style == "ae":
        groups = []
        for li, toks in enumerate(per_line):
            gs = chunk(toks)
            for gi, g in enumerate(gs):
                end = gs[gi + 1][0][0] if gi + 1 < len(gs) else spans[li][1] + 0.12
                groups.append((g, end))
        ae_events(groups, keys, W, H, ev, pops)
        return
    for li, toks in enumerate(per_line):
        gs = chunk(toks)
        for gi, g in enumerate(gs):
            t0 = g[0][0]
            t1 = gs[gi + 1][0][0] if gi + 1 < len(gs) else spans[li][1] + 0.1
            if style == "karaoke":
                txt = " ".join("{\\k%d}%s" % (max(1, int((w[1] - w[0]) * 100)), w[2].upper()) for w in g)
            else:
                txt = (POP if style == "pop" else "") + " ".join(hl(w[2], keys) for w in g)
            ev.append((2, t0, t1, "Cap", txt))
            pops.append(t0)


def overlay_events(ov, t0, t1, ev, pops, hits):
    kind = ov.get("type", "meme"); text = ov.get("text", "")
    text = text.replace("\n", "\\N")
    if kind == "box":
        ev.append((3, t0, t1, "Box", r"{\fad(60,100)\fscx60\fscy60\t(0,140,\fscx100\fscy100)}" + text)); hits.append(t0)
    elif kind == "stamp":
        ev.append((3, t0, t1, "Box", r"{\fad(60,100)\frz-6\fscx150\fscy150\t(0,120,\fscx100\fscy100)}" + text)); hits.append(t0)
    elif kind == "counter":
        v = float(ov.get("value", 0)); steps = 18
        for k in range(steps):
            val = v * ((k + 1) / steps) ** 0.6
            s = f"{int(val):,}" if v >= 100 or float(v).is_integer() else f"{val:.1f}"
            a = t0 + k * 0.05
            ev.append((3, a, a + 0.05 if k < steps - 1 else t1, "Big", r"{\an5\pos($X,$Y)}" + ov.get("prefix", "") + s + ov.get("suffix", "")))
        if ov.get("label"):
            ev.append((3, t0, t1, "Small", r"{\an8\pos($X,$Y2)\fad(100,100)}" + ov["label"].upper()))
        hits.append(t0 + 0.9)
    elif kind == "list":
        items = ov.get("items", []); acc = ""
        for k, it in enumerate(items):
            a = t0 + (t1 - t0) * k / max(1, len(items)) * 0.8
            b = t1 if k == len(items) - 1 else t0 + (t1 - t0) * (k + 1) / max(1, len(items)) * 0.8
            acc = (acc + "\\N" if acc else "") + it
            ev.append((3, a, b, "Meme", r"{\fs76\fad(60,0)}" + acc)); pops.append(a)
        hits.append(t0 + (t1 - t0) * (len(items) - 1) / max(1, len(items)) * 0.8)
    else:  # meme
        ev.append((3, t0, t1, "Meme", r"{\fad(60,120)\frz-4\t(0,120,\frz4)\t(120,240,\frz-2)\t(240,300,\frz0)\fscx90\fscy90\t(0,120,\fscx105\fscy105)}" + text)); hits.append(t0)


# ---------------------------------------------------------------- audio bed
def make_bed(T, hits, pops, cuts, out_music, out_sfx, bpm=104, music=True):
    import numpy as np
    rng = np.random.default_rng(7); N = int(T * SR); tt = np.arange(N) / SR

    def add(buf, sig, at, g=1.0):
        i = int(at * SR); j = min(len(buf), i + len(sig))
        if 0 <= i < len(buf): buf[i:j] += sig[:j - i] * g

    mus = np.zeros(N)
    if music:
        beat = 60 / bpm
        n = int(0.35 * SR); t = np.arange(n) / SR
        kick = np.sin(2 * np.pi * np.cumsum(50 + 90 * np.exp(-t * 30)) / SR) * np.exp(-t * 9)
        n2 = int(0.06 * SR); hat = np.diff(rng.standard_normal(n2), prepend=0) * np.exp(-np.arange(n2) / SR * 60) * 0.25
        notes = [55, 55, 65.4, 49]; t = 0.0; b = 0
        while t < T:
            add(mus, kick, t, 0.9); add(mus, hat, t + beat / 2)
            if b % 2 == 0:
                n3 = int(beat * 1.9 * SR); x3 = np.arange(n3) / SR; f = notes[(b // 8) % 4]
                add(mus, (np.sin(2 * np.pi * f * x3) + 0.3 * np.sin(4 * np.pi * f * x3)) * np.minimum(1, x3 * 40) * np.exp(-x3 * 2.5) * 0.35, t)
            t += beat; b += 1
        mus += sum(np.sin(2 * np.pi * f * tt + np.sin(tt * 0.7)) for f in (110, 130.8, 164.8)) * 0.05
        mus *= np.minimum(1, tt / 1.0) * np.minimum(1, (T - tt) / 1.5)
    sfx = np.zeros(N)
    n = int(0.45 * SR); wh = np.convolve(rng.standard_normal(n), np.ones(8) / 8, "same") * np.sin(np.pi * np.arange(n) / n) ** 2 * 0.6
    n = int(0.6 * SR); t = np.arange(n) / SR; boom = np.sin(2 * np.pi * np.cumsum(40 + 60 * np.exp(-t * 20)) / SR) * np.exp(-t * 5)
    n = int(0.08 * SR); t = np.arange(n) / SR; pop = np.sin(2 * np.pi * (900 - 5000 * t) * t) * np.exp(-t * 50) * 0.4
    for c in cuts: add(sfx, wh, c - 0.15)
    for h in hits: add(sfx, boom, h, 0.8)
    for p in pops: add(sfx, pop, p, 0.35)
    write_wav(out_music, mus * 0.5); write_wav(out_sfx, sfx)


# ---------------------------------------------------------------- build
TRANS = ["slideleft", "circleopen", "wipeup", "slideright", "fadeblack", "zoomin", "smoothleft", "wipedown", "radial"]
MOVES = ["punch", "out", "panr", "in", "panl", "in", "out", "up", "in", "out"]


def build(spec_path):
    spec = json.load(open(spec_path))
    base = os.path.dirname(os.path.abspath(spec_path))
    W, H = map(int, spec.get("size", "1080x1920").lower().split("x"))
    work = os.path.join(base, ".markvideo"); os.makedirs(work, exist_ok=True)
    scenes = spec["scenes"]
    lines, owner = [], []
    for si, s in enumerate(scenes):
        for l in s.get("lines", []):
            lines.append(l); owner.append(si)
    if not lines:
        sys.exit("spec has no lines to narrate")
    log("voice...")
    voice_wav, vtotal, spans, words, ranges = narrate(
        lines, spec.get("voice", "ur-PK-AsadNeural"), spec.get("rate", "+12%"), work,
        float(spec.get("max_gap", 0.12)), float(spec.get("sentence_gap", 0.28)), spec.get("tts") or _pref_tts())
    LEAD = 0.25
    spans = [[a + LEAD, b + LEAD] for a, b in spans]
    words = [[a + LEAD, b + LEAD, w] for a, b, w in words]
    T = vtotal + LEAD + float(spec.get("tail", 0.8))
    # scene windows: from its first line start to the next scene's first line start
    first = {}
    for li, si in enumerate(owner):
        first.setdefault(si, spans[li][0])
    starts = [0.0] + [first[si] - 0.05 for si in range(1, len(scenes))]
    ends = starts[1:] + [T]
    XF = 0.3
    log("scenes...")
    clips = []; hits_pre = []
    for si, s in enumerate(scenes):
        dur = ends[si] - starts[si] + (XF if si < len(scenes) - 1 else 0)
        out = os.path.join(work, f"c{si:02d}.mp4")
        vid = os.path.join(base, s["video"]) if s.get("video") else ""
        if s.get("library"):  # reuse a saved picture or clip from the media library
            try:
                le = next((x for x in lib_index() if x["id"] == s["library"]), None)
                if le and le["kind"] == "clip":
                    vid = os.path.join(base, "clips", f"s{si + 1:02d}_lib.mp4")
                    if not os.path.exists(vid):
                        lib_get(s["library"], vid)
                    if le.get("credit"):
                        CREDITS.append(le["credit"])
                elif le:
                    dst = os.path.join(base, "img", f"s{si + 1:02d}_lib" + os.path.splitext(le["file"])[1])
                    if not os.path.exists(dst):
                        lib_get(s["library"], dst)
                    s = dict(s, image=os.path.relpath(dst, base))
                else:
                    WARN.append(f"scene {si + 1}: library item {s['library']} not found")
            except Exception as e:
                WARN.append(f"scene {si + 1}: library item failed ({str(e)[:60]})")
        fx = [f.lower() for f in (s.get("fx") or [])]
        if any(f in FX_SOUND for f in fx):
            hits_pre.append(starts[si] + 0.05)
        if s.get("map") or s.get("article"):
            try:
                if HERE not in sys.path:
                    sys.path.insert(0, HERE)
                if s.get("map"):
                    import markmap
                    markmap.render(dict(s["map"]), out, W, H, dur)
                else:
                    import markarticle
                    a = s["article"] if isinstance(s["article"], dict) else {"url": s["article"]}
                    markarticle.article_clip(a, out, W, H, dur)
                    CREDITS.append("Article: " + a["url"])
                apply_fx(out, fx, W, H)
                clips.append(out); continue
            except SystemExit as e:
                WARN.append(f"scene {si + 1}: {e}")
            except Exception as e:
                WARN.append(f"scene {si + 1}: {'map' if s.get('map') else 'article'} failed ({str(e)[:80]})")
            s = dict(s, prompt=s.get("prompt") or s.get("title") or
                     " ".join(l.get("caption") or l.get("say", "") for l in s.get("lines", []))[:200])
        if s.get("photo") and not s.get("image"):
            name = s["photo"] if isinstance(s["photo"], str) else s["photo"].get("name", "")
            dst = os.path.join(base, "img", f"s{si + 1:02d}_photo.jpg")
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            try:
                if HERE not in sys.path:
                    sys.path.insert(0, HERE)
                import markarticle
                if not os.path.exists(dst):
                    markarticle.real_photo(name, dst)
                if os.path.exists(dst + ".credit"):
                    CREDITS.append(open(dst + ".credit").read())
                s = dict(s, image=os.path.relpath(dst, base))
            except Exception as e:
                WARN.append(f"scene {si + 1}: no free photo of {name} ({str(e)[:60]}); showing a picture of the words instead")
                s = dict(s, prompt=s.get("prompt") or " ".join(l.get("caption") or l.get("say", "") for l in s.get("lines", []))[:200])
        if s.get("footage") and not (vid and os.path.exists(vid)):
            os.makedirs(os.path.join(base, "clips"), exist_ok=True)
            vid = vid or os.path.join(base, "clips", f"s{si + 1:02d}.mp4")
            cred = vid + ".credit"
            if not os.path.exists(vid):
                try:
                    c = fetch_footage(s["footage"], vid, W >= H, spec.get("footage_source", "auto"))
                    open(cred, "w").write(c)
                    lib_add(vid, "clip", s["footage"], s.get("title", ""), c, spec.get("title", ""))
                    log(f"footage {si + 1}/{len(scenes)}: {c}")
                except Exception as e:
                    # no free clip: fall back to a realistic AI picture of the same thing
                    log(f"footage {si + 1}: {e}; using a realistic picture")
                    vid = ""; s = dict(s, prompt=s.get("prompt") or s["footage"])
                    spec = dict(spec, image_style=spec.get("image_style") if spec.get("image_style") not in (None, "cartoon") else "realistic")
            if vid and os.path.exists(cred):
                CREDITS.append(open(cred).read())
        if vid and os.path.exists(vid):
            st = s.get("clip_start")
            if st is None and os.path.exists(vid + ".start"):
                st = open(vid + ".start").read()
            footage_clip(vid, dur, W, H, out, float(st or 0))
            apply_fx(out, fx, W, H)
            clips.append(out); continue
        if s.get("video") and not s.get("footage"):
            WARN.append(f"scene {si + 1}: video file {s['video']} is missing")
        img = os.path.join(base, s["image"]) if s.get("image") else ""
        meme = s.get("meme")
        prompt = s.get("prompt") or (meme or {}).get("prompt")
        if meme and meme.get("template") in MEME_PANELS and not (img and os.path.exists(img)):
            os.makedirs(os.path.join(base, "img"), exist_ok=True)
            try:
                img = meme_panels(meme["template"], meme.get("prompt", ""), meme.get("texts"), os.path.join(base, "img"),
                                  f"s{si + 1:02d}", spec.get("image_provider", "auto"))
            except Exception as e:
                WARN.append(f"scene {si + 1}: meme panels failed ({str(e)[:60]})")
            prompt = None
        elif meme and meme.get("template"):
            base_t = MEME_TEMPLATES.get(meme["template"], meme["template"])
            prompt = base_t + (", " + meme["prompt"] if meme.get("prompt") else "") + \
                ", newly drawn generic people, not a real person, same composition as the famous meme"
        if not prompt and not (img and os.path.exists(img)):
            # nothing to show: picture the scene's own words instead of a blank card
            prompt = s.get("title") or " ".join(l.get("caption") or l.get("say", "") for l in s.get("lines", []))[:200]
            WARN.append(f"scene {si + 1}: no picture given" + (f" ({s['image']} missing)" if s.get("image") else "") + ", made one from its words")
        if prompt and not (img and os.path.exists(img)):
            os.makedirs(os.path.join(base, "img"), exist_ok=True)
            img = img or os.path.join(base, "img", f"s{si + 1:02d}.jpg")
            pw, ph = (768, 1344) if H > W else (1344, 768)
            if meme:
                pw, ph = 1024, 1024
            if not os.path.exists(img):
                import time
                for tri in range(3):
                    try:
                        istyle = meme.get("style", "meme") if meme else spec.get("image_style", "cartoon")
                        lkey = f"{istyle}|{pw}x{ph}|{prompt}"
                        try:  # same prompt made before: reuse it, no new generation
                            lib_get(lib_id("image", lkey), img); log(f"image {si + 1}/{len(scenes)} from library"); break
                        except Exception:
                            pass
                        used = gen_image(prompt, img, istyle, pw, ph, spec.get("image_provider", "auto"))
                        lib_add(img, "image", lkey, " ".join(x for x in (s.get("title", ""), (meme or {}).get("top", "")) if x), "", spec.get("title", ""))
                        log(f"image {si + 1}/{len(scenes)} via {used}"); break
                    except Exception as e:
                        if tri == 2:
                            WARN.append(f"scene {si + 1}: picture failed ({str(e)[:60]}), shows a plain title card")
                        else:
                            time.sleep(20 * (tri + 1))
        prep = os.path.join(work, f"p{si:02d}.png")
        if meme:
            mc = os.path.join(work, f"m{si:02d}.png")
            meme_card(img, mc, meme.get("top", ""), meme.get("bottom", ""), meme.get("format", "caption"), W, H,
                      fit=meme.get("template") in MEME_PANELS)
            img = mc; hits_pre.append(starts[si] + 0.05)
        prep_image(img, prep, W, H, s.get("title", spec.get("title", "")))
        scene_clip(prep, dur, s.get("move") or ("punch" if meme else MOVES[si % len(MOVES)]), W, H, out)
        apply_fx(out, fx, W, H)
        clips.append(out)
    log("captions...")
    keys = {k.lower().strip(".,") for k in spec.get("keywords", [])}
    style = spec.get("caption_style", "ae")
    ev, pops, hits = [], [], list(hits_pre)
    caption_events(lines, spans, words, ranges, keys, style, ev, pops, W, H)
    hook = spec.get("hook")
    if hook:
        hend = min(spans[0][1] + 0.1, float(hook.get("seconds", 2.2)))
        hl_ = hook["text"].upper().split("\n")
        if len(hl_) > 1:
            hl_[-1] = "{\\c&H0000E1FF&}" + hl_[-1]
        ev.append((4, 0.0, hend, "Hook", r"{\an5\pos($X,$YH)\fscx130\fscy130\t(0,120,\fscx100\fscy100)\frz-3\t(120,220,\frz2)\t(220,300,\frz0)}" + "\\N".join(hl_)))
        if hook.get("sub"):
            ev.append((4, 0.0, hend, "Small", r"{\fad(80,100)}" + hook["sub"].upper()))
        hits.append(0.05)
        # captions under the hook would clash
        ev[:] = [e for e in ev if not (e[3] == "Cap" and e[1] < hend - 0.05)]
    for si, s in enumerate(scenes):
        for ov in s.get("overlays", []):
            a = starts[si] + (ends[si] - starts[si]) * float(ov.get("at", 0.3))
            b = starts[si] + (ends[si] - starts[si]) * float(ov.get("until", 1.0))
            overlay_events(ov, a, b, ev, pops, hits)
    if spec.get("cta"):
        ev.append((3, T - 3.2, T, "Meme", r"{\fad(100,200)\fscx70\fscy70\t(0,150,\fscx100\fscy100)}" + spec["cta"].replace("\n", "\\N").upper()))
    if spec.get("sources"):
        ev.append((1, 0, T, "Small", r"{\an1\pos(40,$YS)\fs28\alpha&H60&}" + spec["sources"]))
    body = "".join(f"Dialogue: {l},{ts(a)},{ts(b)},{st},,0,0,0,,{x}\n" for l, a, b, st, x in sorted(ev, key=lambda e: e[1]))
    body = (body.replace("$X", str(W // 2)).replace("$YH", str(int(H * 0.42))).replace("$Y2", str(int(H * 0.38)))
            .replace("$YS", str(H - 40)).replace("$Y", str(int(H * 0.32))))
    ass = os.path.join(work, "subs.ass")
    open(ass, "w").write(ass_header(W, H, style) + body)
    log("audio bed...")
    music = os.path.join(work, "music.wav"); sfx = os.path.join(work, "sfx.wav")
    make_bed(T, hits, pops, starts[1:], music, sfx, music=spec.get("music", True))
    log("render...")
    out = os.path.join(base, spec.get("out", "video.mp4"))
    tmp = os.path.join(work, "render.mp4")
    inp = []
    for c in clips: inp += ["-i", c]
    n = len(clips)
    inp += ["-i", voice_wav, "-i", music, "-i", sfx]
    f = []; last = "[0:v]"
    for k in range(1, n):
        tr = scenes[k].get("transition") or TRANS[(k - 1) % len(TRANS)]
        f.append(f"{last}[{k}:v]xfade=transition={tr}:duration={XF}:offset={starts[k]:.3f}[v{k}]"); last = f"[v{k}]"
    bar = int(14 * min(W, H) / 1080)
    f.append(f"color=c=0xFFE100:s={W}x{bar}:d={T:.2f}[bar]")
    fontsdir = FONTS.replace(":", "\\:")
    f.append(f"{last}[bar]overlay=x='-{W}+{W}*t/{T:.2f}':y=0:shortest=1,ass='{ass}':fontsdir='{fontsdir}',format=yuv420p[vout]")
    d = int(LEAD * 1000)
    f.append(f"[{n}:a]aresample={SR},adelay={d}|{d},volume={spec.get('voice_gain', 1.6)},asplit[vo][vk]")
    f.append(f"[{n+1}:a]volume={spec.get('music_gain', 0.55)}[mus]")
    f.append(f"[{n+2}:a]volume=0.8[sfx]")
    f.append("[mus][vk]sidechaincompress=threshold=0.05:ratio=6:attack=20:release=300[duck]")
    f.append(f"[vo][duck][sfx]amix=inputs=3:normalize=0,alimiter=limit=0.95,atrim=0:{T:.2f}[aout]")
    sh(["ffmpeg", "-y", "-loglevel", "error", *inp, "-filter_complex", ";".join(f), "-map", "[vout]", "-map", "[aout]",
        "-t", f"{T:.2f}", "-c:v", "libx264", "-preset", spec.get("preset", "veryfast"), "-crf", "21", "-r", str(FPS),
        "-c:a", "aac", "-b:a", "160k", "-ac", "2", "-movflags", "+faststart", tmp])
    shutil.move(tmp, out)
    thumb = os.path.splitext(out)[0] + "_cover.jpg"
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-ss", "0.6", "-i", out, "-frames:v", "1", thumb])
    log(f"done {out} ({T:.1f}s)")
    res = {"video": out, "cover": thumb, "seconds": round(T, 1)}
    if ".markvideo_ch" not in out:  # chapters are checked once, after joining
        res.update(check(out, quiet=True))
    if CREDITS:
        cred = os.path.splitext(out)[0] + "_credits.txt"
        open(cred, "w").write("Footage credits\n" + "\n".join(dict.fromkeys(CREDITS)) + "\n")
        res["credits"] = cred
    print(json.dumps(res))
    return res


def build_any(spec_path, sample=False):
    """Short spec -> build(). Spec with "chapters" -> one render per chapter, joined.
    sample=True renders only about the first 45-60 s so the user can approve the look."""
    spec = json.load(open(spec_path))
    base = os.path.dirname(os.path.abspath(spec_path))
    chapters = spec.get("chapters")
    if not chapters:
        if sample:
            spec = dict(spec); spec["scenes"] = take_seconds(spec["scenes"], 55)
            spec["out"] = os.path.splitext(spec.get("out", "video.mp4"))[0] + "_sample.mp4"
            p = os.path.join(base, ".sample.json"); json.dump(spec, open(p, "w")); return build(p)
        return build(spec_path)
    common = {k: v for k, v in spec.items() if k not in ("chapters", "scenes", "out", "hook", "cta")}
    if sample:
        chapters = [dict(chapters[0], scenes=take_seconds(chapters[0]["scenes"], 55))]
    parts = []
    for ci, ch in enumerate(chapters):
        sub = dict(common)
        sub["scenes"] = ch["scenes"]
        sub["out"] = f".markvideo_ch/ch{ci + 1:02d}.mp4"
        if ci == 0 and spec.get("hook"):
            sub["hook"] = spec["hook"]
        elif ch.get("title"):
            sub["hook"] = {"text": ch["title"], "sub": f"chapter {ci + 1}", "seconds": 2.2}
        if ci == len(chapters) - 1 and spec.get("cta") and not sample:
            sub["cta"] = spec["cta"]
        cdir = os.path.join(base, ".markvideo_ch"); os.makedirs(cdir, exist_ok=True)
        sp = os.path.join(cdir, f"ch{ci + 1:02d}.json")
        key = json.dumps(sub, sort_keys=True)
        outp = os.path.join(base, sub["out"])
        if os.path.exists(outp) and os.path.exists(sp) and open(sp).read() == key:
            log(f"chapter {ci + 1}/{len(chapters)} unchanged, reusing"); parts.append(outp); continue
        open(sp, "w").write(key)
        log(f"chapter {ci + 1}/{len(chapters)}: {ch.get('title', '')}")
        # each chapter renders from the project folder so img/ and clips/ are shared
        tmp = os.path.join(base, f".ch{ci + 1:02d}.json"); json.dump(sub, open(tmp, "w"))
        build(tmp); parts.append(outp)
    out = os.path.join(base, spec.get("out", "video.mp4"))
    if sample:
        out = os.path.splitext(out)[0] + "_sample.mp4"
    lst = os.path.join(base, ".markvideo_ch", "list.txt")
    open(lst, "w").write("".join(f"file '{os.path.abspath(p)}'\n" for p in parts))
    sh(["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", lst, "-c", "copy", "-movflags", "+faststart", out])
    T = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", out],
                             capture_output=True, text=True).stdout or 0)
    thumb = os.path.splitext(out)[0] + "_cover.jpg"
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-ss", "0.6", "-i", out, "-frames:v", "1", thumb])
    res = {"video": out, "cover": thumb, "seconds": round(T, 1), "chapters": len(parts)}
    res.update(check(out, quiet=True))
    if CREDITS or os.path.exists(os.path.join(base, ".credits")):
        cred = os.path.splitext(out)[0] + "_credits.txt"
        open(cred, "w").write("Footage credits\n" + "\n".join(dict.fromkeys(CREDITS)) + "\n"); res["credits"] = cred
    log(f"done {out} ({T / 60:.1f} min)")
    print(json.dumps(res))


def check(path, quiet=False, step=None):
    """Look through the finished video: how much of it is black, and where."""
    T = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                             capture_output=True, text=True).stdout or 0)
    step = step or max(2.0, T / 150)
    dark, t = [], 1.0
    while t < T - 0.5:
        if luma(path, t) < 14:
            dark.append(round(t))
        t += step
    n = max(1, int((T - 1.5) / step) + 1)
    res = {"dark_percent": round(100 * len(dark) / n, 1)}
    if dark:
        res["dark_at_seconds"] = dark[:40]
    if WARN:
        res["warnings"] = list(dict.fromkeys(WARN))
    res["ok"] = res["dark_percent"] < 5 and not WARN
    if not quiet:
        print(json.dumps(res))
    return res


def take_seconds(scenes, secs, wps=2.6):
    """First scenes whose narration fits in about [secs] seconds."""
    out, n = [], 0
    for sc in scenes:
        out.append(sc)
        n += sum(len(l.get("say", "").split()) for l in sc.get("lines", []))
        if n / wps >= secs:
            break
    return out


SPEC = """{
  "title": "France kyun jal raha hai",
  "out": "france_short.mp4",
  "size": "1080x1920",              // 1080x1920 Short, 720x1280 fast, 1920x1080 long video
  "voice": "ur-PK-AsadNeural",      // run: markvideo.py voices ur | hi | en
  "rate": "+12%",
  "caption_style": "ae",            // ae (word boxes, default) | pop | karaoke | minimal
  "tts": "edge",                    // default = Settings > Media generation pick. edge (free, any language) |
                                    // cloudflare (voice "aura-2-en:apollo", "melotts:en") | elevenlabs[:model] (voice = id) |
                                    // openai[:model] (voice onyx/alloy/nova...) | google[:model] (voice Charon/Kore...)
  "image_style": "cartoon",         // cartoon | anime | realistic | 3d | comic | your own words
  "image_provider": "auto",         // auto = Settings > Media generation pick, then any connected:
                                    // cloudflare[:model] google openai together fal replicate stability pollinations
  "hook": {"text": "FRANCE JAL RAHA HAI", "sub": "ek school se shuru hua"},
  "keywords": ["France", "Macron", "curfew"],
  "cta": "Comment karo\\nSubscribe",
  "sources": "Sources: BBC, Le Monde (Oct 2026)",
  "scenes": [
    {"prompt": "a city hall on fire at night, rioters", "move": "punch",   // or "image": "img/fire.png"
     "lines": [{"say": "Urdu/Hindi script for the voice", "caption": "Roman caption (optional)"}],
     "overlays": [{"type": "meme", "text": "WELL...\\nTHAT ESCALATED QUICKLY", "at": 0.4, "until": 1.0}]}
  ]
}
overlay types: meme | box | stamp | counter {value,label,prefix,suffix} | list {items:[...]}
scene kinds (pick one per scene):
  "prompt": "..."                      AI picture in image_style
  "footage": "putin speech kremlin"   real free footage (Pexels/Pixabay/Wikimedia Commons/NASA), credits saved
  "video": "clips/x.mp4", "clip_start": 3   your own clip
  "meme": {"prompt": "office guy staring at empty wallet", "top": "Salary aate hi EMI:", "format": "caption"}
  "meme": {"template": "distracted-boyfriend", "top": "Jab salary aati hai"}   look-alike remake (one picture)
  "meme": {"template": "drake-yes-no", "texts": ["Savings", "Naya iPhone EMI pe"]}   multi-panel remake, one text per panel
          templates: run `markvideo.py memes`
  "map": {"highlight": ["Pakistan", "Tajikistan"], "points": [{"city": "Lahore"}], "lines": [{"from": "Kabul", "to": "Lahore"}],
          "theme": "dark", "title": "..."}   real-border map, animated zoom (markmap.py, no image model)
  "article": {"url": "https://www.bbc.com/...", "highlight": "exact words to mark"}   news/Wikipedia proof card
          over a real screenshot, marker sweeps the words (markarticle.py); a short quote only
  "photo": "Shehbaz Sharif"   real free photo (Wikimedia Commons) of a person/place, credit saved; use for real people
  "fx": ["shake", "deepfry", "boom"]   meme effects on any scene: shake deepfry bw sad red glitch zoom flash,
          sounds: boom bruh ding
  "transition": "slideleft"   into this scene: fade fadeblack fadewhite slideleft slideright slideup slidedown
          wipeleft wiperight wipeup wipedown circleopen circleclose radial zoomin smoothleft smoothright pixelize
          dissolve hblur squeezeh distance (ffmpeg xfade names)
  "library": "<id>"  reuse a saved picture/clip (find ids: markvideo.py library find "words" [image|clip])
          format caption = desi meme-page card, classic = white text on the picture
long video: {"size": "1920x1080", "hook": {...}, "chapters": [{"title": "...", "scenes": [...]}, ...]}
  build spec.json --sample  -> renders only the first ~55 s (show it before the full video)
  chapters render one by one and unchanged chapters are reused, then joined.
"""

if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__); print(SPEC); sys.exit(0)
    cmd = sys.argv[1]
    if cmd == "setup":
        setup()
    elif cmd == "voices":
        asyncio.run(_voices(sys.argv[2] if len(sys.argv) > 2 else "ur"))
    elif cmd == "build":
        build_any(sys.argv[2], sample="--sample" in sys.argv)
    elif cmd == "memes":  # list look-alike meme templates
        for k, v in MEME_TEMPLATES.items(): print(f"{k}: {v[:90]}")
        for k, (lay, _, ps) in MEME_PANELS.items(): print(f"{k}: {len(ps)} panels ({lay}), texts = one per panel")
    elif cmd == "library":  # library status | find words [image|clip] | get ID out
        sub = sys.argv[2] if len(sys.argv) > 2 else "status"
        if sub == "status":
            print(json.dumps(lib_status(), indent=1))
        elif sub == "find":
            kind = sys.argv[4] if len(sys.argv) > 4 else None
            for e in lib_find(sys.argv[3], kind):
                print(json.dumps({k: e[k] for k in ("id", "kind", "prompt", "tags", "video", "created")}, ensure_ascii=False))
        elif sub == "get":
            print(json.dumps(lib_get(sys.argv[3], sys.argv[4]), ensure_ascii=False))
    elif cmd == "check":  # check video.mp4 -> dark_percent, dark_at_seconds
        check(sys.argv[2])
    elif cmd == "footage":  # footage "query" out.mp4 [portrait]
        print(fetch_footage(sys.argv[2], sys.argv[3], "portrait" not in sys.argv))
    elif cmd == "image":  # image "prompt" out.jpg [style] [WxH]
        st = sys.argv[4] if len(sys.argv) > 4 else "cartoon"
        w, h = map(int, (sys.argv[5] if len(sys.argv) > 5 else "768x1344").split("x"))
        print(gen_image(sys.argv[2], sys.argv[3], st, w, h))
    elif cmd == "providers":
        tok, acc = cf_env()
        print(json.dumps({"images_in_order": [f"{n}{':' + m if m else ''}" for n, m in image_order()],
                          "voice_default": _pref_tts(),
                          "voices": ["edge (free, many languages incl. ur/hi)"] +
                                    (["cloudflare aura-2-en (costly: ~4 min a free day), melotts"] if tok and acc else []) +
                                    (["elevenlabs (best, ur/hi too)"] if _env("ELEVENLABS_API_KEY") else []) +
                                    (["openai gpt-4o-mini-tts"] if _env("OPENAI_API_KEY") else []) +
                                    (["google gemini tts"] if _env("GEMINI_API_KEY") else []),
                          "prefs": media_prefs()}))
    else:
        print(__doc__)
