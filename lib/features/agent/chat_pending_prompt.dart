part of 'chat_view.dart';

// A prompt waiting to be sent once the engine is ready.

class _PendingPrompt {
  final String text;
  final String? agent;
  final List<Attachment> attachments;

  /// What the bubble shows: what the user typed (tokens and their words).
  final String display;

  /// A server slash command to run instead of a prompt, with its arguments.
  final OcCommand? command;
  final String args;

  /// Skills picked in the composer; their SKILL.md is sent along (hidden).
  final List<String> skills;

  /// Tools picked in the composer; their TOOL.md is sent along (hidden).
  final List<String> tools;
  const _PendingPrompt(this.text, this.agent, this.attachments,
      {required this.display, this.command, this.args = '', this.skills = const [], this.tools = const []});
}
