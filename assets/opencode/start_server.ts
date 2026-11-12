// Mark `start_server` tool for OpenCode.
//
// Copied by the Mark app to ~/.config/opencode/tools/start_server.ts (global
// custom tool location, https://opencode.ai/docs/custom-tools/). Starts a
// long-running process (dev server, watcher) fully detached so the chat never
// blocks, waits for its URL to answer, and returns the URL + log path.
import { tool } from "@opencode-ai/plugin"

function sh(cmd: string, cwd?: string) {
  const p = Bun.spawnSync(["bash", "-lc", cmd], { cwd, stdout: "pipe", stderr: "pipe" })
  return { code: p.exitCode, out: (p.stdout?.toString() ?? "") + (p.stderr?.toString() ?? "") }
}

function q(s: string) {
  return "'" + s.replace(/'/g, "'\\''") + "'"
}

export default tool({
  description:
    "Start a long-running process (dev server, static server, watcher) in the background and return " +
    "its URL. ALWAYS use this instead of running servers with bash. Example: command " +
    "\"npm run dev -- --host 127.0.0.1 --port 5173\", port 5173.",
  args: {
    command: tool.schema.string().describe("Shell command that starts the server"),
    port: tool.schema.number().optional().describe("Port the server listens on (used to verify and build the URL)"),
    cwd: tool.schema.string().optional().describe("Working directory (defaults to the project directory)"),
    name: tool.schema.string().optional().describe("Short name for the log file, e.g. 'vite'"),
    wait_seconds: tool.schema.number().optional().describe("How long to wait for the port to answer (default 40)"),
  },
  async execute(args, context: any) {
    const cwd = args.cwd || context?.directory || context?.worktree || process.cwd()
    const name = (args.name || args.command.split(/\s+/)[0] || "server").replace(/[^a-zA-Z0-9_-]/g, "") || "server"
    const log = `/tmp/mui-${name}.log`
    if (args.port) sh(`fuser -k ${args.port}/tcp 2>/dev/null || true`)
    const launch = `cd ${q(cwd)} && (setsid nohup bash -lc ${q(args.command)} > ${q(log)} 2>&1 < /dev/null & echo $!)`
    const started = sh(launch)
    const pid = started.out.trim().split("\n").pop()
    const url = args.port ? `http://127.0.0.1:${args.port}` : undefined
    let ok = false
    if (url) {
      const deadline = Date.now() + (args.wait_seconds ?? 40) * 1000
      while (Date.now() < deadline) {
        try {
          const r = await fetch(url, { signal: AbortSignal.timeout(2000) })
          if (r.status < 500) { ok = true; break }
        } catch {}
        await Bun.sleep(1000)
      }
    } else {
      await Bun.sleep(3000)
    }
    const tail = sh(`tail -n 20 ${q(log)} 2>/dev/null`).out
    return JSON.stringify({
      started: true,
      pid,
      url,
      responding: url ? ok : undefined,
      log,
      stop: pid ? `kill ${pid}` : undefined,
      recent_output: tail,
      next: ok
        ? "Server is up. The app already shows the user a live preview card; do not paste the URL."
        : url
          ? "Server did not answer yet. Read the log, fix the error, and call start_server again."
          : "Process started in the background.",
    })
  },
})
