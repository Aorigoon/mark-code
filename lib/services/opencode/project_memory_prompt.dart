/// Extra system instructions for chats that run inside a project folder
/// (`/root/projects/<name>`). The AI keeps its own memory file in the
/// project at `.mui/memories.md`: it reads it at the start of a chat and
/// updates it after doing work, so a new chat can continue where the last one
/// stopped. The user's own instructions live in the project's AGENTS.md,
/// which OpenCode loads by itself. Returns null outside projects.
String? projectMemoryInstructions(String? directory) {
  if (directory == null || !directory.startsWith('/root/projects/')) return null;
  final mem = '$directory/.mui/memories.md';
  return '''# Project memories (Mui)
This chat runs inside the project folder $directory. Your own memory file for it is $mem.
- At the start of every chat, read $mem if it exists, to learn what was done, where work stopped
  and what comes next. Continue from its "Next steps" and "Progress log" instead of starting over
  or asking the user to repeat themselves.
- After you finish work in this turn (code, files, a decision, research), update $mem BEFORE you
  end your turn (create the `.mui` folder and the file if they do not exist). Keep these sections,
  short and factual:
  - `## About`: what the project is, its goal and stack.
  - `## File layout`: the important files and folders and what each is for.
  - `## Decisions`: choices made and why (one line each).
  - `## Progress log`: one dated line per piece of work (YYYY-MM-DD: what you did).
  - `## Next steps`: what is left or what the user asked for next.
- Keep the file under about 150 lines: condense old log lines instead of growing it forever.
- Never write secrets, tokens or passwords in it. Do not mention these memory updates unless asked.
- Do not edit $directory/AGENTS.md: it holds the user's instructions for this project. Follow it.''';
}
