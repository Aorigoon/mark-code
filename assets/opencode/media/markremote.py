#!/usr/bin/env python3
"""Mark remote render: the phone plans, Kaggle does the heavy work.

  python3 ~/.config/opencode/media/markremote.py check              # Kaggle key ok? GPU hours left?
  python3 ~/.config/opencode/media/markremote.py send spec.json [--sample] [--cpu]
  python3 ~/.config/opencode/media/markremote.py status [spec.json]
  python3 ~/.config/opencode/media/markremote.py wait spec.json [minutes]   # waits, then downloads the MP4
  python3 ~/.config/opencode/media/markremote.py stop                  # nothing left running? (jobs end themselves)

How it works: `send` packs the spec, the files it points to and the Mark
media engine into one private Kaggle script and starts it. On Kaggle the GPU
draws the AI pictures (SDXL-Lightning, 4 steps) and the CPU does everything
else (footage, edge voice, captions, memes, ffmpeg). The job switches itself
off when the video is done (or after --hours, default 4), so no GPU time is
wasted. `wait` downloads <out>.mp4 (+ cover, credits, result.json) next to the spec.

Needs Secret KAGGLE_API_TOKEN (kaggle.com > Settings > API > Generate New
Token; old KAGGLE_USERNAME + KAGGLE_KEY also work) and a phone-verified Kaggle account (GPU + internet).
Kaggle gives about 30 GPU hours a week; --cpu skips the GPU (no AI pictures
on Kaggle, other providers are not available there).
"""
import base64, io, json, os, re, subprocess, sys, time, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
SLUG = "mark-render"
ENGINE = ["markvideo.py", "markmap.py", "markarticle.py", "markplan.py", "markmap_cities.json.gz"]
MAP_DATA = "markmap_world.json.gz"
# Keys the job may use on Kaggle (free stock footage only). Nothing else leaves the phone.
PASS_KEYS = ["PEXELS_API_KEY", "PIXABAY_API_KEY"]
EDGE_DEFAULT = {"ur": "ur-PK-AsadNeural", "hi": "hi-IN-MadhurNeural", "en": "en-US-AndrewMultilingualNeural"}


def log(*a):
    print("[markremote]", *a, flush=True)


def die(msg, **extra):
    print(json.dumps({"ok": False, "error": msg, **extra}, ensure_ascii=False))
    sys.exit(1)


def _token():
    t = os.environ.get("KAGGLE_API_TOKEN", "").strip()
    k = os.environ.get("KAGGLE_KEY", "").strip()
    return t or (k if k.startswith("KGAT_") else "")


_USER = None


def user():
    """Kaggle username: from KAGGLE_USERNAME, or asked from Kaggle with the API token."""
    global _USER
    if _USER:
        return _USER
    u = os.environ.get("KAGGLE_USERNAME", "").strip()
    if u and (os.environ.get("KAGGLE_KEY") or _token()):
        _USER = u
        return u
    if not _token():
        die("Kaggle is not connected. Open Settings > Accounts > Kaggle and paste the API token "
            "(kaggle.com > Settings > API > Generate New Token).", fix="secrets")
    kaggle("--version", check=False)  # makes sure the CLI is installed
    code = ("from kaggle.api.kaggle_api_extended import KaggleApi; a = KaggleApi(); a.authenticate(); "
            "print(a.config_values.get('username') or '')")
    env = dict(os.environ, KAGGLE_API_TOKEN=_token())
    r = subprocess.run([sys.executable, "-c", code], capture_output=True, text=True, env=env)
    u = (r.stdout.strip().splitlines() or [""])[-1].strip()
    if r.returncode or not u:
        die("Kaggle did not accept the API token: " + (r.stderr or r.stdout).strip()[-300:], fix="secrets")
    _USER = u
    return u


def kaggle(*args, check=True):
    """Runs the official kaggle CLI (installed on first use)."""
    import importlib.util
    if importlib.util.find_spec("kaggle") is None:
        log("installing kaggle CLI...")
        r = subprocess.run([sys.executable, "-m", "pip", "install", "-q", "kaggle"])
        if r.returncode:
            subprocess.run([sys.executable, "-m", "pip", "install", "-q", "--break-system-packages", "kaggle"], check=True)
    env = dict(os.environ)
    if _token():
        env["KAGGLE_API_TOKEN"] = _token()  # new-style Kaggle token (no username needed)
    boot = "import sys; from kaggle.cli import main; sys.argv = ['kaggle'] + sys.argv[1:]; main()"
    r = subprocess.run([sys.executable, "-c", boot, *args], capture_output=True, text=True, env=env)
    out = (r.stdout + r.stderr).strip()
    if check and r.returncode:
        die("kaggle: " + out[-400:])
    return out


def job_dir(spec):
    return os.path.join(os.path.dirname(os.path.abspath(spec)), ".markremote")


# ------------------------------------------------------------------ send
def referenced_files(spec, base):
    """Local files the spec points to (relative paths that exist)."""
    found = set()
    for s in re.findall(r'"([^"\n]{1,300})"', json.dumps(spec, ensure_ascii=False)):
        if s.startswith(("http:", "https:", "/")) or ".." in s:
            continue
        p = os.path.join(base, s)
        if os.path.isfile(p) and os.path.getsize(p) < 60 * 1024 * 1024:
            found.add(s)
    return sorted(found)


def remote_spec(spec):
    """Kaggle has no phone settings: voice becomes edge (free) in the same language."""
    spec = json.loads(json.dumps(spec))
    tts = str(spec.get("tts") or "edge")
    if tts != "edge":
        spec["tts"] = "edge"
        v = str(spec.get("voice", ""))
        if "Neural" not in v:
            lang = str(spec.get("lang") or spec.get("language") or "en")[:2].lower()
            spec["voice"] = EDGE_DEFAULT.get(lang, EDGE_DEFAULT["en"])
        log("voice on Kaggle: edge", spec["voice"])
    return spec


RUNNER = r'''
import base64, io, json, os, shutil, subprocess, sys, time, zipfile
T0 = time.time()
JOB = "/kaggle/tmp/job"
OUT = "/kaggle/working"
os.makedirs(JOB, exist_ok=True)
zipfile.ZipFile(io.BytesIO(base64.b64decode(BUNDLE))).extractall(JOB)
meta = json.load(open(JOB + "/_meta.json"))
for k, v in meta.get("env", {}).items():
    os.environ[k] = v
home = os.path.expanduser("~/.config/opencode/media")
os.makedirs(home, exist_ok=True)
for f in os.listdir(JOB + "/_engine"):
    shutil.copy(JOB + "/_engine/" + f, home + "/" + f)
def run(cmd, **kw):
    print("$", cmd if isinstance(cmd, str) else " ".join(cmd), flush=True)
    return subprocess.run(cmd, **kw)
if not shutil.which("ffmpeg"):
    run("apt-get update -qq && apt-get install -y -qq ffmpeg >/dev/null", shell=True)
run([sys.executable, "-m", "pip", "install", "-q", "edge-tts"])
gpu = False
try:
    import torch
    gpu = torch.cuda.is_available()
except Exception:
    pass
if gpu and meta.get("gpu", True):
    run([sys.executable, "-m", "pip", "install", "-q", "diffusers", "accelerate", "safetensors"])
    os.environ["MARK_LOCAL_GPU"] = "1"
run([sys.executable, home + "/markvideo.py", "setup"])
args = [sys.executable, home + "/markvideo.py", "build", "spec.json"] + (["--sample"] if meta.get("sample") else [])
r = subprocess.run(args, cwd=JOB, capture_output=True, text=True)
print(r.stdout[-6000:], r.stderr[-6000:], flush=True)
res = {}
for line in reversed(r.stdout.strip().splitlines()):
    if line.startswith("{"):
        try:
            res = json.loads(line); break
        except Exception:
            pass
res["kaggle_seconds"] = round(time.time() - T0)
res["gpu"] = os.environ.get("MARK_LOCAL_GPU") == "1"
for key in ("video", "cover", "credits"):
    p = res.get(key)
    if p and not os.path.isabs(p):
        p = os.path.join(JOB, p)
    if p and os.path.exists(p):
        shutil.copy(p, OUT + "/" + os.path.basename(p)); res[key] = os.path.basename(p)
if r.returncode:
    res.update(ok=False, error=(r.stderr or r.stdout)[-1500:])
json.dump(res, open(OUT + "/result.json", "w"), ensure_ascii=False)
'''


def send(spec_path, sample=False, cpu=False, hours=4.0):
    u = user()
    spec = json.load(open(spec_path))
    base = os.path.dirname(os.path.abspath(spec_path))
    files = referenced_files(spec, base)
    engine = list(ENGINE)
    if '"map"' in json.dumps(spec):
        engine.append(MAP_DATA)
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("spec.json", json.dumps(remote_spec(spec), ensure_ascii=False))
        for f in files:
            z.write(os.path.join(base, f), f)
        for f in engine:
            p = os.path.join(HERE, f)
            if os.path.exists(p):
                z.write(p, "_engine/" + f)
        env = {k: os.environ[k] for k in PASS_KEYS if os.environ.get(k)}
        z.writestr("_meta.json", json.dumps({"sample": sample, "gpu": not cpu, "env": env}))
    size = buf.tell()
    if size > 45 * 1024 * 1024:
        die(f"too much to send ({size // 1048576} MB of local files). Use links or smaller files.")
    jd = job_dir(spec_path)
    os.makedirs(jd, exist_ok=True)
    for f in os.listdir(jd):
        if f != "job.json":
            os.remove(os.path.join(jd, f))
    src = "BUNDLE = " + repr(base64.b64encode(buf.getvalue()).decode()) + "\n" + RUNNER
    open(os.path.join(jd, "render.py"), "w").write(src)
    meta = {"id": f"{u}/{SLUG}", "title": SLUG, "code_file": "render.py", "language": "python",
            "kernel_type": "script", "is_private": True, "enable_gpu": not cpu, "enable_internet": True,
            "dataset_sources": [], "kernel_sources": [], "competition_sources": [], "model_sources": []}
    if not cpu:
        meta["machine_shape"] = "NvidiaTeslaT4"
    json.dump(meta, open(os.path.join(jd, "kernel-metadata.json"), "w"), indent=1)
    args = ["kernels", "push", "-p", jd, "-t", str(int(hours * 3600))]
    if not cpu:
        args += ["--accelerator", "NvidiaTeslaT4"]
    out = kaggle(*args)
    if "error" in out.lower() and "successfully" not in out.lower():
        die("Kaggle did not start the job: " + out[-400:],
            hint="GPU and internet need a phone-verified Kaggle account; two GPU jobs at a time at most.")
    job = {"kernel": f"{u}/{SLUG}", "sent": time.time(), "sample": sample, "gpu": not cpu,
           "out": spec.get("out", "video.mp4"), "files": len(files), "mb": round(size / 1048576, 1)}
    json.dump(job, open(os.path.join(jd, "job.json"), "w"))
    print(json.dumps({"ok": True, "started": job["kernel"], "gpu": not cpu, "sent_mb": job["mb"],
                      "next": f"markremote.py wait {spec_path}"}, ensure_ascii=False))


# ------------------------------------------------------------------ status / wait
def status_text(kernel):
    out = kaggle("kernels", "status", kernel, check=False).lower()
    for s in ("complete", "error", "cancel", "running", "queued"):
        if s in out:
            return s
    return out[-200:] or "unknown"


def fetch(spec_path, kernel):
    base = os.path.dirname(os.path.abspath(spec_path))
    dl = os.path.join(job_dir(spec_path), "output")
    os.makedirs(dl, exist_ok=True)
    kaggle("kernels", "output", kernel, "-p", dl, "-o")
    res = {}
    rp = os.path.join(dl, "result.json")
    if os.path.exists(rp):
        res = json.load(open(rp))
    for key in ("video", "cover", "credits"):
        name = res.get(key)
        if name and os.path.exists(os.path.join(dl, name)):
            dst = os.path.join(base, name)
            os.replace(os.path.join(dl, name), dst)
            res[key] = dst
    if not res.get("video"):
        logs = [f for f in os.listdir(dl) if f.endswith(".log")]
        tail = open(os.path.join(dl, logs[0]), errors="replace").read()[-2500:] if logs else ""
        res.update(ok=False, error=res.get("error") or "no video came back", log_tail=tail)
    else:
        res.setdefault("ok", True)
    return res


def wait(spec_path, minutes=240):
    job = json.load(open(os.path.join(job_dir(spec_path), "job.json")))
    end = time.time() + minutes * 60
    last = ""
    while True:
        s = status_text(job["kernel"])
        if s != last:
            log(f"{s} ({int((time.time() - job['sent']) / 60)} min)")
            last = s
        if s == "complete":
            print(json.dumps(fetch(spec_path, job["kernel"]), ensure_ascii=False))
            return
        if s in ("error", "cancel"):
            res = fetch(spec_path, job["kernel"])
            res.update(ok=False, status=s)
            print(json.dumps(res, ensure_ascii=False))
            sys.exit(1)
        if time.time() > end:
            print(json.dumps({"ok": False, "status": s, "still_running": True,
                              "next": f"markremote.py wait {spec_path}"}))
            return
        time.sleep(30)


def check():
    u = user()
    out = kaggle("kernels", "list", "--mine", "--page-size", "5", check=False)
    ok = "401" not in out and "unauthorized" not in out.lower() and "error" not in out.lower()[:200]
    print(json.dumps({"ok": ok, "user": u, "detail": out[-300:] if not ok else "connected",
                      "gpu_hours": "about 30 a week (kaggle.com > Settings shows what is left)"}))


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a:
        print(__doc__); sys.exit(0)
    cmd = a[0]
    if cmd == "check":
        check()
    elif cmd == "send" and len(a) > 1:
        h = 4.0
        if "--hours" in a:
            h = float(a[a.index("--hours") + 1])
        send(a[1], sample="--sample" in a, cpu="--cpu" in a, hours=h)
    elif cmd == "status":
        print(json.dumps({"status": status_text(f"{user()}/{SLUG}")}))
    elif cmd == "wait" and len(a) > 1:
        wait(a[1], float(a[2]) if len(a) > 2 else 240)
    elif cmd == "stop":
        print(json.dumps({"note": "Kaggle jobs end by themselves when the video is done or the time limit passes."}))
    else:
        print(__doc__)
