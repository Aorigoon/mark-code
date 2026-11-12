#!/usr/bin/env python3
"""mark-clean: find and remove caches and leftovers inside Mark's Linux.

  scan [--days N]         list what can go, with sizes (nothing is deleted)
  clean [--days N]        delete SAFE items: package caches, temp files,
                          finished video work folders older than N days
  remove-pkg NAME...      uninstall apt / pip / npm packages + autoremove
  unused [--days N]       apt packages whose programs were not run in N days

Safe items never include the user's projects, outputs (mp4/png in out
folders), skills, settings, logins or the OpenCode engine itself.
"""
import os, sys, shutil, time, glob, json, subprocess

HOME = os.path.expanduser("~")
NOW = time.time()

def size(p):
    if os.path.isfile(p) or os.path.islink(p):
        try: return os.lstat(p).st_size
        except OSError: return 0
    t = 0
    for r, _, fs in os.walk(p, onerror=lambda e: None):
        for f in fs:
            try: t += os.lstat(os.path.join(r, f)).st_size
            except OSError: pass
    return t

def age_days(p):
    newest = 0
    try: newest = os.lstat(p).st_mtime
    except OSError: return 0
    if os.path.isdir(p):
        for r, _, fs in os.walk(p, onerror=lambda e: None):
            for f in fs[:200]:
                try: newest = max(newest, os.lstat(os.path.join(r, f)).st_mtime)
                except OSError: pass
    return (NOW - newest) / 86400

def human(n):
    for u in ("B", "KB", "MB", "GB"):
        if n < 1024: return f"{n:.0f} {u}" if u == "B" else f"{n:.1f} {u}"
        n /= 1024
    return f"{n:.1f} TB"

def candidates(days):
    """(path, kind, why) — kind 'cache' is safe to delete any time."""
    out = []
    caches = [
        ("/var/cache/apt/archives", "apt downloaded .deb files"),
        ("/var/lib/apt/lists", "apt package lists (re-downloaded by apt update)"),
        (f"{HOME}/.cache/pip", "pip download cache"),
        (f"{HOME}/.npm/_cacache", "npm cache"),
        (f"{HOME}/.bun/install/cache", "bun cache"),
        (f"{HOME}/.cache/yarn", "yarn cache"),
        (f"{HOME}/.cache/go-build", "go build cache"),
        (f"{HOME}/.cache/huggingface", "downloaded AI model cache"),
        (f"{HOME}/.cache/node-gyp", "node-gyp headers"),
        (f"{HOME}/.cache/ms-playwright", "playwright browsers"),
    ]
    for p, why in caches:
        if os.path.exists(p): out.append((p, "cache", why))
    # anything else in ~/.cache untouched for N days
    for p in glob.glob(f"{HOME}/.cache/*"):
        if p not in [c[0] for c in caches] and not p.endswith("opencode") and age_days(p) > days:
            out.append((p, "cache", f"unused cache, {age_days(p):.0f} days old"))
    # temp files
    for p in glob.glob("/tmp/*") + glob.glob("/var/tmp/*"):
        if age_days(p) > 1: out.append((p, "cache", "old temp file"))
    # finished video work folders (.markvideo) — renders stay, scratch goes
    for p in glob.glob(f"{HOME}/**/.markvideo", recursive=True):
        if age_days(p) > days: out.append((p, "cache", f"video scratch folder, {age_days(p):.0f} days old"))
    for p in glob.glob(f"{HOME}/**/__pycache__", recursive=True)[:300]:
        out.append((p, "cache", "python bytecode"))
    return out

def cmd_scan(days):
    items = [(p, k, w, size(p)) for p, k, w in candidates(days)]
    items = [i for i in items if i[3] > 0]
    items.sort(key=lambda i: -i[3])
    total = sum(i[3] for i in items)
    for p, k, w, s in items[:60]:
        print(f"{human(s):>9}  {p}  — {w}")
    print(f"\nTotal removable: {human(total)}")
    print(json.dumps({"total_bytes": total, "items": len(items)}))

def rm(p):
    try:
        if os.path.isdir(p) and not os.path.islink(p):
            if p in ("/var/cache/apt/archives", "/var/lib/apt/lists"):
                for c in os.listdir(p):
                    q = os.path.join(p, c)
                    if c in ("partial", "lock"): continue
                    shutil.rmtree(q, ignore_errors=True) if os.path.isdir(q) else os.remove(q)
            else:
                shutil.rmtree(p, ignore_errors=True)
        else:
            os.remove(p)
        return True
    except OSError:
        return False

def cmd_clean(days):
    freed = 0
    for p, k, w in candidates(days):
        s = size(p)
        if s and rm(p):
            freed += s; print(f"removed {human(s):>9}  {p}")
    subprocess.run("apt-get clean >/dev/null 2>&1; pip cache purge >/dev/null 2>&1; npm cache clean --force >/dev/null 2>&1",
                   shell=True)
    print(f"\nFreed {human(freed)}")

def cmd_unused(days):
    try:
        manual = subprocess.run(["apt-mark", "showmanual"], capture_output=True, text=True).stdout.split()
    except FileNotFoundError:
        print("apt not found"); return
    rows = []
    for pkg in manual:
        files = subprocess.run(["dpkg", "-L", pkg], capture_output=True, text=True).stdout.split("\n")
        bins = [f for f in files if f.startswith(("/usr/bin/", "/usr/sbin/", "/bin/")) and os.path.isfile(f)]
        if not bins: continue
        last = max(os.stat(b).st_atime for b in bins)
        idle = (NOW - last) / 86400
        if idle > days:
            sz = subprocess.run(["dpkg-query", "-Wf", "${Installed-Size}", pkg], capture_output=True, text=True).stdout
            rows.append((idle, pkg, int(sz or 0) * 1024))
    rows.sort(reverse=True)
    for idle, pkg, sz in rows:
        print(f"{pkg:<28} {human(sz):>9}  not run for {idle:.0f} days")
    if not rows: print(f"No apt package idle for more than {days} days.")
    print("\nNote: access times can be approximate on Android; ask the user before removing.")

def cmd_remove(names):
    for n in names:
        r = subprocess.run(["dpkg", "-s", n], capture_output=True)
        if r.returncode == 0:
            subprocess.run(["apt-get", "remove", "-y", "--purge", n]); continue
        if subprocess.run(["pip", "show", n], capture_output=True).returncode == 0:
            subprocess.run(["pip", "uninstall", "-y", n, "--break-system-packages"]); continue
        subprocess.run(["npm", "uninstall", "-g", n])
    subprocess.run("apt-get autoremove -y --purge >/dev/null 2>&1; apt-get clean", shell=True)
    print("done")

def main():
    a = sys.argv[1:]
    if not a: print(__doc__); return
    days = 7
    if "--days" in a:
        i = a.index("--days"); days = float(a[i + 1]); del a[i:i + 2]
    c = a[0]
    if c == "scan": cmd_scan(days)
    elif c == "clean": cmd_clean(days)
    elif c == "unused": cmd_unused(days)
    elif c == "remove-pkg": cmd_remove(a[1:])
    else: print(__doc__)

if __name__ == "__main__":
    main()
