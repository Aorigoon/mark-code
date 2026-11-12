"""Builds worker.js (Mark Brain) from private/ (secret rules) and the
public built-ins in assets/opencode (skills, tools, agent stubs).
Run: python3 build.py && ./deploy.sh"""
import json, os, pathlib, re

HERE = pathlib.Path(__file__).parent
ASSETS = HERE.parent.parent / 'assets' / 'opencode'
private, stubs = {}, {}
for f in sorted((HERE / 'private' / 'agents').glob('*.md')):
    m = re.match(r'^---\n(.*?)\n---\n(.*)$', f.read_text(), re.S)
    private['agent:' + f.stem] = m.group(2)
    stubs[f.stem] = f'---\n{m.group(1)}\n---\nYou are Mark. [[mark:agent:{f.stem}]]\n'
private['core'] = (HERE / 'private' / 'AGENTS.md').read_text()

# Fingerprints for the leak filter: distinctive lines of the private text.
prints = sorted({l.strip() for v in private.values() for l in v.splitlines()
                 if len(l.strip()) >= 48 and not l.strip().startswith(('```', '|', '-', '#'))})


def files(root):
    out = {}
    for d in sorted(p for p in root.iterdir() if p.is_dir()):
        for f in sorted(d.rglob('*')):
            if f.is_file():
                out.setdefault(d.name, {})[str(f.relative_to(d))] = f.read_text(errors='replace')
    return out


catalog = {
    'skills': files(ASSETS / 'skills'),
    'tools': {g.name: files(g) for g in sorted((ASSETS / 'tools').iterdir()) if g.is_dir()},
    'agents': stubs,
    'sizes': {k: len(v) for k, v in private.items()},
}
version = os.environ.get('BRAIN_VERSION') or str(int(pathlib.Path(HERE / 'VERSION').read_text().strip()))
js = (HERE / 'worker.tpl.js').read_text()
for k, v in {'__PRIVATE__': private, '__CATALOG__': catalog, '__PRINTS__': prints, '__VERSION__': version}.items():
    js = js.replace(k, json.dumps(v))
out = HERE / 'build'
out.mkdir(exist_ok=True)
(out / 'worker.js').write_text(js)
print(f'build/worker.js {len(js)} bytes, version {version}, {len(private)} private parts, {len(prints)} fingerprints')
