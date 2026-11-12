---
name: tool-maker
description: Make a new reusable tool (a TOOL.md with instructions plus an optional script) so Mark can use it again next time. Use when a job needs a repeatable step no existing tool covers, when cloning or writing a skill that needs its own helpers, or when the user asks for a new tool.
metadata:
  opencode/slash: "true"
---
# Tool maker

A tool is a small, reusable piece of work: a `TOOL.md` that says exactly when and how to use it,
plus (usually) a script that does the work. Tools live in
`~/.config/opencode/mark-tools/<group>/<name>/` and show in Settings > Tools. A skill decides WHAT
to do; its tools do the steps.

## When to make one
- The same multi-step job came up before or clearly will again (a converter, a scraper of a public
  API, a checker, a formatter, a report).
- A skill you are writing or cloning needs helpers: make them tools and link them to that skill.
- Not for one-off commands - just run those.

## How
1. Check first: `mark_tools` action `list` - reuse or improve an existing tool instead of a copy.
2. Write and TEST the script in a temp folder (python3 or bash; no secrets inside - read keys from
   env vars the user saved with `request_secret`). Print a short help when run with no args.
3. Save it: `mark_tools` action `create` with
   - `name`: kebab-case, short (`pdf-merge`, `yt-thumb-check`)
   - `description`: one line - what it does and when to use it
   - `group`: a family name (`youtube`, `pdf`, `web`...) - default `my-tools`
   - `instructions`: the TOOL.md body - usage, inputs, outputs, examples, limits
   - `files`: `{ "script.py": "<code>" }` - written next to TOOL.md
   - `skill` (optional): the skill that manages it; the tool is added to that skill's
     "Added tools" list so it is found next time
4. Run it once from its saved path to prove it works, then tell the user in one line that a new tool
   was added (Settings > Tools).

Built-in tools are read-only; to change one, make a new tool with a new name.
