#!/usr/bin/env python3
"""Mark YouTube uploader (YouTube Data API v3, stdlib only).

  yt_upload.py auth                      sign in once (device code: open google.com/device, type the code)
  yt_upload.py whoami                    which channel is connected
  yt_upload.py upload video.mp4 meta.json   upload (private by default)
  yt_upload.py update VIDEO_ID meta.json    change title/description/tags/privacy of a video
  yt_upload.py thumb VIDEO_ID thumb.jpg     set a custom thumbnail
  yt_upload.py banner banner.png            set the channel banner (2560x1440, < 6 MB)
  yt_upload.py logout

Needs YOUTUBE_CLIENT_ID and YOUTUBE_CLIENT_SECRET (Accounts > YouTube, or request_secret):
a Google Cloud OAuth client of type "TVs and Limited Input devices" with YouTube Data API v3 on.
The sign-in token is kept in ~/.config/opencode/mark-tools/youtube/oauth.json (never printed).

meta.json: {"title", "description", "tags": [], "categoryId": "27", "privacy": "private|unlisted|public",
            "publishAt": "2026-10-25T14:00:00+05:00", "madeForKids": false, "syntheticMedia": false,
            "language": "ur", "notifySubscribers": true}
Safety: "public" (or publishAt) is refused unless yt-policy's last check passed for this video
(~/.config/opencode/mark-tools/youtube/policy/last_check.json) or --force is given by the user's request.
Profile pictures cannot be set through the API; the user changes that in YouTube Studio.
"""
import json, os, sys, time, urllib.error, urllib.parse, urllib.request

HOME = os.path.expanduser("~/.config/opencode/mark-tools/youtube")
TOK = os.path.join(HOME, "oauth.json")
SCOPE = "https://www.googleapis.com/auth/youtube"
API = "https://www.googleapis.com/youtube/v3"
UP = "https://www.googleapis.com/upload/youtube/v3"


def _env(k):
    v = os.environ.get(k, "").strip()
    if not v:
        p = os.path.expanduser("~/.mark/secrets.env")
        if os.path.exists(p):
            for line in open(p, encoding="utf-8", errors="ignore"):
                line = line.strip().removeprefix("export ")
                if line.startswith(k + "="):
                    v = line.split("=", 1)[1].strip().strip("'\"")
    return v


def _req(url, data=None, headers=None, method=None, timeout=120):
    h = dict(headers or {})
    if isinstance(data, dict):
        data = urllib.parse.urlencode(data).encode()
        h.setdefault("Content-Type", "application/x-www-form-urlencoded")
    r = urllib.request.Request(url, data=data, headers=h, method=method)
    try:
        with urllib.request.urlopen(r, timeout=timeout) as resp:
            body = resp.read()
            return resp.status, dict(resp.headers), (json.loads(body) if body[:1] in (b"{", b"[") else body)
    except urllib.error.HTTPError as e:
        body = e.read()
        try:
            return e.code, dict(e.headers), json.loads(body)
        except Exception:
            return e.code, dict(e.headers), body


def _client():
    cid, sec = _env("YOUTUBE_CLIENT_ID"), _env("YOUTUBE_CLIENT_SECRET")
    if not cid or not sec:
        sys.exit("NEED_CLIENT: save YOUTUBE_CLIENT_ID and YOUTUBE_CLIENT_SECRET first (Accounts > YouTube).")
    return cid, sec


def auth():
    cid, sec = _client()
    st, _, d = _req("https://oauth2.googleapis.com/device/code", {"client_id": cid, "scope": SCOPE})
    if st != 200:
        sys.exit(f"Google refused the sign-in start ({st}): {d}. The OAuth client must be type 'TVs and Limited Input devices'.")
    print(json.dumps({"open": d["verification_url"], "code": d["user_code"], "expires_in": d["expires_in"]}), flush=True)
    wait = d.get("interval", 5)
    end = time.time() + d["expires_in"]
    while time.time() < end:
        time.sleep(wait)
        st, _, t = _req("https://oauth2.googleapis.com/token", {
            "client_id": cid, "client_secret": sec, "device_code": d["device_code"],
            "grant_type": "urn:ietf:params:oauth:grant-type:device_code"})
        if st == 200:
            t["expires_at"] = time.time() + t.get("expires_in", 3600) - 60
            os.makedirs(HOME, exist_ok=True)
            with open(TOK, "w") as f:
                json.dump(t, f)
            os.chmod(TOK, 0o600)
            print("SIGNED_IN"); whoami(); return
        err = t.get("error") if isinstance(t, dict) else ""
        if err == "slow_down":
            wait += 5
        elif err != "authorization_pending":
            sys.exit(f"Sign-in failed: {t}")
    sys.exit("Sign-in code expired; run auth again.")


def token():
    if not os.path.exists(TOK):
        sys.exit("NOT_SIGNED_IN: run `yt_upload.py auth` first.")
    t = json.load(open(TOK))
    if time.time() < t.get("expires_at", 0):
        return t["access_token"]
    cid, sec = _client()
    st, _, n = _req("https://oauth2.googleapis.com/token", {
        "client_id": cid, "client_secret": sec, "refresh_token": t["refresh_token"], "grant_type": "refresh_token"})
    if st != 200:
        sys.exit(f"NOT_SIGNED_IN: the YouTube sign-in expired ({n}); run auth again.")
    t.update(n); t["expires_at"] = time.time() + n.get("expires_in", 3600) - 60
    with open(TOK, "w") as f:
        json.dump(t, f)
    return t["access_token"]


def H(extra=None):
    h = {"Authorization": "Bearer " + token()}
    h.update(extra or {})
    return h


def whoami():
    st, _, d = _req(f"{API}/channels?part=snippet,statistics&mine=true", headers=H())
    if st != 200 or not d.get("items"):
        sys.exit(f"Could not read the channel ({st}): {d}")
    c = d["items"][0]
    print(json.dumps({"channel": c["snippet"]["title"], "id": c["id"],
                      "subscribers": c["statistics"].get("subscriberCount"), "videos": c["statistics"].get("videoCount")}))
    return c["id"]


def _policy_ok(video_file):
    p = os.path.join(HOME, "policy", "last_check.json")
    if not os.path.exists(p):
        return False, "no yt-policy check found"
    c = json.load(open(p))
    if not c.get("passed"):
        return False, "last yt-policy check did not pass: " + "; ".join(c.get("fails", []))
    v = c.get("video")
    if v and video_file and os.path.basename(v) != os.path.basename(video_file):
        return False, f"last check was for {v}"
    return True, ""


def _body(m):
    sn = {k: v for k, v in {"title": m.get("title"), "description": m.get("description"), "tags": m.get("tags"),
                            "categoryId": str(m.get("categoryId", "27")), "defaultLanguage": m.get("language"),
                            "defaultAudioLanguage": m.get("language")}.items() if v}
    stt = {"privacyStatus": m.get("privacy", "private"), "selfDeclaredMadeForKids": bool(m.get("madeForKids", False)),
           "containsSyntheticMedia": bool(m.get("syntheticMedia", False))}
    if m.get("publishAt"):
        stt["privacyStatus"] = "private"; stt["publishAt"] = m["publishAt"]
    return {"snippet": sn, "status": stt}


def _guard(m, video, force):
    goes_public = m.get("privacy") == "public" or m.get("publishAt")
    if goes_public and not force:
        ok, why = _policy_ok(video)
        if not ok:
            sys.exit(f"REFUSED_PUBLIC: {why}. Run yt-policy check first, or upload private.")


def upload(path, meta_path, force=False):
    m = json.load(open(meta_path, encoding="utf-8"))
    if len(m.get("title", "")) > 100:
        sys.exit("Title is over 100 characters.")
    _guard(m, path, force)
    body = json.dumps(_body(m)).encode()
    size = os.path.getsize(path)
    notify = "true" if m.get("notifySubscribers", True) else "false"
    st, hd, d = _req(f"{UP}/videos?uploadType=resumable&part=snippet,status&notifySubscribers={notify}", body, H({
        "Content-Type": "application/json; charset=UTF-8", "X-Upload-Content-Length": str(size),
        "X-Upload-Content-Type": "video/*"}), "POST")
    if st != 200:
        sys.exit(f"Upload start failed ({st}): {d}")
    loc = hd.get("Location") or hd.get("location")
    chunk = 8 * 1024 * 1024
    sent = 0
    with open(path, "rb") as f:
        while sent < size:
            f.seek(sent)
            part = f.read(chunk)
            end = sent + len(part) - 1
            for attempt in range(5):
                st, hd, d = _req(loc, part, H({"Content-Length": str(len(part)),
                                               "Content-Range": f"bytes {sent}-{end}/{size}"}), "PUT", timeout=600)
                if st in (200, 201, 308):
                    break
                if st in (500, 502, 503, 504):
                    time.sleep(2 ** attempt); continue
                sys.exit(f"Upload failed ({st}): {d}")
            if st in (200, 201):
                print(json.dumps({"uploaded": d["id"], "url": f"https://youtu.be/{d['id']}",
                                  "privacy": d["status"]["privacyStatus"], "publishAt": d["status"].get("publishAt")}))
                return d["id"]
            rng = hd.get("Range") or hd.get("range") or f"bytes=0-{end}"
            sent = int(rng.split("-")[-1]) + 1
            print(f"progress {100 * sent // size}%", flush=True)
    sys.exit("Upload ended without a video id.")


def update(vid, meta_path, force=False):
    m = json.load(open(meta_path, encoding="utf-8"))
    _guard(m, None, force)
    st, _, cur = _req(f"{API}/videos?part=snippet,status&id={vid}", headers=H())
    if st != 200 or not cur.get("items"):
        sys.exit(f"Video not found ({st}).")
    item = cur["items"][0]
    b = _body(m)
    item["snippet"].update(b["snippet"])
    for k in ("privacyStatus", "publishAt", "selfDeclaredMadeForKids", "containsSyntheticMedia"):
        if k in b["status"] and (k != "privacyStatus" or "privacy" in m or "publishAt" in m):
            item["status"][k] = b["status"][k]
    payload = {"id": vid, "snippet": item["snippet"], "status": item["status"]}
    st, _, d = _req(f"{API}/videos?part=snippet,status", json.dumps(payload).encode(),
                    H({"Content-Type": "application/json"}), "PUT")
    if st != 200:
        sys.exit(f"Update failed ({st}): {d}")
    print(json.dumps({"updated": vid, "title": d["snippet"]["title"], "privacy": d["status"]["privacyStatus"]}))


def thumb(vid, img):
    ct = "image/png" if img.lower().endswith(".png") else "image/jpeg"
    st, _, d = _req(f"{UP}/thumbnails/set?videoId={vid}", open(img, "rb").read(), H({"Content-Type": ct}), "POST")
    if st != 200:
        sys.exit(f"Thumbnail failed ({st}): {d}  (custom thumbnails need a phone-verified channel)")
    print(json.dumps({"thumbnail_set": vid}))


def banner(img):
    if os.path.getsize(img) > 6 * 1024 * 1024:
        sys.exit("Banner must be under 6 MB.")
    ct = "image/png" if img.lower().endswith(".png") else "image/jpeg"
    st, _, d = _req(f"{UP}/channelBanners/insert", open(img, "rb").read(), H({"Content-Type": ct}), "POST")
    if st not in (200, 201):
        sys.exit(f"Banner upload failed ({st}): {d}")
    url = d["url"]
    st, _, c = _req(f"{API}/channels?part=brandingSettings&mine=true", headers=H())
    ch = c["items"][0]
    bs = ch.get("brandingSettings", {})
    bs.setdefault("image", {})["bannerExternalUrl"] = url
    st, _, r = _req(f"{API}/channels?part=brandingSettings", json.dumps({"id": ch["id"], "brandingSettings": bs}).encode(),
                    H({"Content-Type": "application/json"}), "PUT")
    if st != 200:
        sys.exit(f"Setting the banner failed ({st}): {r}")
    print(json.dumps({"banner_set": True}))


if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if x != "--force"]
    force = "--force" in sys.argv
    if not a:
        print(__doc__); sys.exit(0)
    c = a[0]
    if c == "auth": auth()
    elif c == "whoami": whoami()
    elif c == "upload": upload(a[1], a[2], force)
    elif c == "update": update(a[1], a[2], force)
    elif c == "thumb": thumb(a[1], a[2])
    elif c == "banner": banner(a[1])
    elif c == "logout":
        if os.path.exists(TOK): os.remove(TOK)
        print("SIGNED_OUT")
    else:
        print(__doc__)
