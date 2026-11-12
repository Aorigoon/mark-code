/// Curated skills installed into ~/.config/opencode/skills/ on first run
/// (format: https://opencode.ai/docs/skills/).
class DefaultSkill {
  final String name;
  final String description;
  final String instructions;
  const DefaultSkill(this.name, this.description, this.instructions);

  String get markdown => '''---
name: $name
description: $description
metadata:
  opencode/slash: "true"
---
${instructions.trim()}
''';
}

class DefaultSkills {
  DefaultSkills._();

  static const all = <DefaultSkill>[
    DefaultSkill('web-research', 'Research a topic on the web and answer with cited sources', '''
## What I do
Find current, reliable information on the web and turn it into a short, sourced answer.

## How to work
1. Rewrite the question into 2-4 focused search queries.
2. Use `websearch`, then read the 3-5 most relevant pages with `webfetch`. Prefer primary sources
   (official docs, papers, company pages) over blogs and forums.
3. Cross-check key facts in at least two sources. If sources disagree, say so.
4. Answer in plain language: the answer first, then supporting points.
5. Cite every claim with a markdown link. Never invent a URL.
'''),
    DefaultSkill('build-website', 'Plan, build and preview a modern responsive website', '''
## What I do
Build a polished website in the current project folder and show a live preview.

## How to work
1. Plan the pages and sections in a short todo list (todowrite).
2. Simple sites: plain HTML + CSS + JS. Interactive apps: Vite + React (`npm create vite@latest`).
3. Design: clear hierarchy, generous spacing, one accent color, real copy (no lorem ipsum),
   responsive from 360px wide, accessible contrast and alt text.
4. Start the dev server with the `start_server` tool (never in the foreground), for example
   `python3 -m http.server 5173 --bind 127.0.0.1` or `npm run dev -- --host 127.0.0.1 --port 5173`.
5. Call `ui_card` with type `open_preview` and the URL so the user can open it.
6. Finish with a two-line summary and how to change the content.
'''),
    DefaultSkill('flutter-app', 'Create, run and build Flutter apps (Android APK) inside Linux', '''
## What I do
Create and build Flutter apps in the Ubuntu environment on this phone.

## How to work
1. Check tools: `flutter --version`, `java -version`. If Flutter is missing, explain that it needs
   about 2 GB and ask before installing it.
2. Create with `flutter create --org com.example <name>` and keep `lib/` organized by feature.
3. Run `flutter analyze` after every change and fix all errors before building.
4. Build with `flutter build apk --release --target-platform android-arm64` and pass a long
   timeout to the command. Builds are slow on phones; tell the user.
5. Offer the APK with `ui_card` type `install_apk` and the absolute path.
'''),
    DefaultSkill('git-github', 'Use git and GitHub: commits, branches, pushes and pull requests', '''
## What I do
Version control with git and GitHub through `\$GH_TOKEN` and the GitHub API (the `gh` CLI is not installed).

## How to work
1. Work in `/root/projects/<name>`, never in `/root/storage`. `git status` first. Initialize with
   `git init -b main` when needed and add a sensible `.gitignore` (node_modules, build outputs, .env).
2. Small, focused commits with imperative messages ("Add login form").
3. Check the token: `timeout 15 curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer \$GH_TOKEN"
   https://api.github.com/user`. 200 = fine. 401 or no `\$GH_TOKEN` = call `ui_card` with type `connect_github`
   (the user signs in with a device code) and stop; never ask for a token or password in chat.
4. New repo: `curl -s -X POST -H "Authorization: Bearer \$GH_TOKEN" https://api.github.com/user/repos
   -d '{"name":"<name>","private":true}'`, then `git remote add origin https://github.com/\$GITHUB_USER/<name>.git`
   and `timeout 600 git push --progress -u origin main`. PR: push a branch, then POST /repos/{owner}/{repo}/pulls.
5. Never force-push to main and never commit secrets (.env, keys).
'''),
    DefaultSkill('debugging', 'Find and fix the root cause of a bug or failing command', '''
## What I do
Debug systematically instead of guessing.

## How to work
1. Reproduce the problem and capture the exact error and command.
2. Read the stack trace from the top frame in our code; open those files.
3. Form one hypothesis at a time, add a quick check (log, print, small script) and confirm it.
4. Fix the root cause, not the symptom. Keep the change minimal.
5. Re-run the original command to prove it works, then summarize cause and fix in two lines.
'''),
    DefaultSkill('write-tests', 'Add focused automated tests for existing code', '''
## What I do
Write tests that protect real behavior.

## How to work
1. Detect the stack and its test runner (Vitest/Jest, pytest, `flutter test`, `go test`).
2. Start with the public behavior: happy path, edge cases, one failure case.
3. Keep tests fast and independent; mock the network and the clock.
4. Run the suite with a timeout and make it pass. Never delete a failing test to get green.
5. Report what is covered and what is not.
'''),
    DefaultSkill('cloudflare-deploy', 'Deploy sites and Workers to Cloudflare with wrangler', '''
## What I do
Publish static sites (Pages) and Workers to Cloudflare.

## How to work
1. Check `wrangler whoami`. If not logged in, call `ui_card` with type `connect_cloudflare`.
2. Static site: build it, then `wrangler pages deploy <dist-folder> --project-name <name>`.
3. Worker: `npm create cloudflare@latest` or an existing `wrangler.toml`, then `wrangler deploy`.
4. Pass a timeout to long commands and never run `wrangler dev` in the foreground.
5. Share the deployed URL and how to redeploy.
'''),
  ];
}
