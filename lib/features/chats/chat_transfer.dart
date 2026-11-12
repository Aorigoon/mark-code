import '../../services/opencode/models/models.dart';
import '../agent/state/agent_controller.dart';

/// Moves chat context between folders/chats. OpenCode ties a session to its
/// directory, so "moving" creates a chat in the target and gives it the old
/// conversation as context (noReply), without asking the model anything.
class ChatTransfer {
  ChatTransfer._();

  static String transcript(String sessionId) {
    final store = AgentController.instance.store;
    final title = store.session(sessionId)?.title ?? 'Chat';
    final b = StringBuffer('Context from an earlier chat "$title":\n\n');
    for (final e in store.messages(sessionId)) {
      final t = e.plainText.trim();
      if (t.isEmpty) continue;
      b.writeln(e.info.isUser ? 'User: $t' : 'Assistant: $t');
      b.writeln();
    }
    var s = b.toString();
    if (s.length > 60000) s = '${s.substring(0, 60000)}\n…(trimmed)';
    return s;
  }

  /// The whole conversation as readable Markdown (for share / download),
  /// including the commands that ran.
  static String markdown(String sessionId) {
    final store = AgentController.instance.store;
    final title = store.session(sessionId)?.title ?? 'Chat';
    final b = StringBuffer('# $title\n\n');
    for (final e in store.messages(sessionId)) {
      final who = e.info.isUser ? 'You' : 'Mark';
      final t = e.plainText.trim();
      final cmds = [
        for (final p in e.parts)
          if (p is OcToolPart && p.tool == 'bash' && (p.input['command'] ?? '').toString().isNotEmpty)
            p.input['command'].toString(),
      ];
      if (t.isEmpty && cmds.isEmpty) continue;
      b.writeln('**$who**\n');
      if (t.isNotEmpty) b.writeln('$t\n');
      if (cmds.isNotEmpty) {
        b.writeln('```bash');
        for (final c in cmds) {
          b.writeln(c);
        }
        b.writeln('```\n');
      }
    }
    return b.toString();
  }

  /// New chat in [directory] (a project folder) seeded with [sessionId]'s context.
  static Future<OcSession?> moveTo(String sessionId, String? directory) async {
    final agent = AgentController.instance;
    if (!agent.store.hasMessages(sessionId)) await agent.loadMessages(sessionId);
    final text = transcript(sessionId);
    final title = agent.store.session(sessionId)?.title;
    final previous = agent.client.directory;
    try {
      agent.client.directory = directory;
      final s = await agent.client.createSession(title: title);
      await agent.client.promptAsync(s.id, text: text, noReply: true);
      return s;
    } finally {
      agent.client.directory = previous;
    }
  }

  /// Adds [sourceId]'s conversation into [targetId] as context.
  static Future<void> mergeInto(String sourceId, String targetId) async {
    final agent = AgentController.instance;
    if (!agent.store.hasMessages(sourceId)) await agent.loadMessages(sourceId);
    await agent.client.promptAsync(targetId, text: transcript(sourceId), noReply: true);
    await agent.loadMessages(targetId);
  }
}
