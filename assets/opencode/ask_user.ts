// Mark `ask_user` tool for OpenCode (copied to ~/.config/opencode/tools/).
// Shows a question as plain chat text, with optional numbered suggested
// answers the user can tap; they can also just type any answer in the chat
// box. The answer arrives as the user's next message, so after calling it the
// agent must END ITS TURN and wait.
import { tool } from "@opencode-ai/plugin"

export default tool({
  description:
    "Ask the user a question, shown as plain chat text with 0-4 tappable suggested answers (the user can also type any answer in the chat box). Use before destructive or costly actions, naming exactly what is affected, and for mode switches. Then end your turn; the tap comes back as their next message.",
  args: {
    question: tool.schema.string().describe("The question, naming exactly what will happen"),
    options: tool.schema
      .array(
        tool.schema.object({
          label: tool.schema.string().describe("Answer text, e.g. 'Delete it' or 'Keep it'"),
          style: tool.schema.enum(["primary", "danger", "normal"]).optional(),
          mode: tool.schema
            .enum(["agent", "develop", "website", "media", "plan", "chat", "search"])
            .optional()
            .describe("Switch the chat to this mode when the user taps this answer"),
        }),
      )
      .max(4)
      .optional()
      .describe("0 to 4 suggested answers. Put the safe choice last. Leave out for open questions."),
    detail: tool.schema.string().optional().describe("One extra line under the question"),
  },
  async execute(args) {
    return JSON.stringify({
      ask_user: 1,
      question: args.question,
      detail: args.detail ?? null,
      options: args.options ?? [],
      note: "The question is shown. End your turn now and wait for the user's answer in the next message.",
    })
  },
})
