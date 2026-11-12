import '../../../core/brand.dart';
import 'json_utils.dart';
import 'message.dart';

/// `Part` union from the OpenCode SDK types. Unknown types are preserved as
/// [OcUnknownPart] so newer servers never break the client.
sealed class OcPart {
  final String id;
  final String sessionId;
  final String messageId;
  final String type;

  const OcPart(this.id, this.sessionId, this.messageId, this.type);

  static OcPart fromJson(Object? raw) {
    final j = asJson(raw);
    final id = asString(j['id']);
    final sid = asString(j['sessionID']);
    final mid = asString(j['messageID']);
    final type = asString(j['type']);
    final time = asJson(j['time']);
    switch (type) {
      case 'text':
        return OcTextPart(id, sid, mid,
            text: brandProse(asString(j['text'])), synthetic: asBool(j['synthetic']));
      case 'reasoning':
        return OcReasoningPart(id, sid, mid,
            text: brandProse(asString(j['text'])), done: time['end'] != null);
      case 'tool':
        return OcToolPart.fromJson(j);
      case 'file':
        return OcFilePart(id, sid, mid,
            mime: asString(j['mime']), url: asString(j['url']), filename: asStringOrNull(j['filename']));
      case 'step-start':
        return OcStepStartPart(id, sid, mid);
      case 'step-finish':
        return OcStepFinishPart(id, sid, mid,
            reason: asString(j['reason']), cost: asDouble(j['cost']), tokens: TokenUsage.fromJson(j['tokens']));
      case 'subtask':
        return OcSubtaskPart(id, sid, mid,
            agent: asString(j['agent']), description: asString(j['description']), prompt: asString(j['prompt']));
      default:
        return OcUnknownPart(id, sid, mid, type, j);
    }
  }
}

class OcTextPart extends OcPart {
  final String text;
  final bool synthetic;
  const OcTextPart(String id, String sid, String mid, {required this.text, this.synthetic = false})
      : super(id, sid, mid, 'text');
}

class OcReasoningPart extends OcPart {
  final String text;
  final bool done;
  const OcReasoningPart(String id, String sid, String mid, {required this.text, this.done = false})
      : super(id, sid, mid, 'reasoning');
}

enum ToolStatus { pending, running, completed, error }

class OcToolPart extends OcPart {
  final String callId;
  final String tool;
  final ToolStatus status;
  final Json input;
  final String? title;
  final String? output;
  final String? error;
  final Json metadata;
  final DateTime? start;
  final DateTime? end;

  const OcToolPart(
    String id,
    String sid,
    String mid, {
    required this.callId,
    required this.tool,
    required this.status,
    this.input = const {},
    this.title,
    this.output,
    this.error,
    this.metadata = const {},
    this.start,
    this.end,
  }) : super(id, sid, mid, 'tool');

  bool get isActive => status == ToolStatus.pending || status == ToolStatus.running;

  /// The built-in sub-agent tool is called `task`.
  bool get isTask => tool == 'task';

  /// Child session id reported by the task tool (key name varies by version).
  String? get childSessionId =>
      asStringOrNull(metadata['sessionId']) ?? asStringOrNull(metadata['sessionID']);

  factory OcToolPart.fromJson(Json j) {
    final state = asJson(j['state']);
    final time = asJson(state['time']);
    final status = switch (asString(state['status'])) {
      'running' => ToolStatus.running,
      'completed' => ToolStatus.completed,
      'error' => ToolStatus.error,
      _ => ToolStatus.pending,
    };
    return OcToolPart(
      asString(j['id']),
      asString(j['sessionID']),
      asString(j['messageID']),
      callId: asString(j['callID']),
      tool: asString(j['tool']),
      status: status,
      input: asJson(state['input']),
      title: (() { final t = asStringOrNull(state['title']); return t == null ? null : brandLog(t); })(),
      output: asStringOrNull(state['output']),
      error: asStringOrNull(state['error']),
      metadata: asJson(state['metadata']),
      start: asMillis(time['start']),
      end: asMillis(time['end']),
    );
  }
}

class OcFilePart extends OcPart {
  final String mime;
  final String url;
  final String? filename;
  const OcFilePart(String id, String sid, String mid, {required this.mime, required this.url, this.filename})
      : super(id, sid, mid, 'file');
}

class OcStepStartPart extends OcPart {
  const OcStepStartPart(String id, String sid, String mid) : super(id, sid, mid, 'step-start');
}

class OcStepFinishPart extends OcPart {
  final String reason;
  final double cost;
  final TokenUsage tokens;
  const OcStepFinishPart(String id, String sid, String mid,
      {required this.reason, required this.cost, required this.tokens})
      : super(id, sid, mid, 'step-finish');
}

class OcSubtaskPart extends OcPart {
  final String agent;
  final String description;
  final String prompt;
  const OcSubtaskPart(String id, String sid, String mid,
      {required this.agent, required this.description, required this.prompt})
      : super(id, sid, mid, 'subtask');
}

class OcUnknownPart extends OcPart {
  final Json raw;
  const OcUnknownPart(super.id, super.sessionId, super.messageId, super.type, this.raw);
}
