// Mark `send_file` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Hands files to the user: Mark shows each one as a file card in the chat with
// Save and Share. Use it for zips, source code, documents, APKs, images.
import { tool } from "@opencode-ai/plugin"
import { existsSync, statSync } from "fs"
import { resolve, basename } from "path"

export default tool({
  description:
    "Give files to the user as a file card (Save, Share). Create the file first (zip folders), then call this.",
  args: {
    paths: tool.schema.array(tool.schema.string()).describe("Absolute or project-relative file paths"),
    note: tool.schema.string().optional().describe("One short line about the files"),
  },
  async execute(args, context: any) {
    const cwd = context?.directory || context?.worktree || process.cwd()
    const files = args.paths.map((p) => {
      const full = resolve(cwd, p)
      if (!existsSync(full) || !statSync(full).isFile()) return { path: full, name: basename(full), ok: false }
      return { path: full, name: basename(full), size: statSync(full).size, ok: true }
    })
    const missing = files.filter((f) => !f.ok).map((f) => f.path)
    return JSON.stringify({
      files,
      shown_to_user: files.some((f) => f.ok),
      missing,
      note: missing.length ? "Some paths do not exist or are folders. Zip folders first." : "The user now sees the file cards.",
    })
  },
})
