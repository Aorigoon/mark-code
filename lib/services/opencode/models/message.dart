import 'json_utils.dart';
import 'part.dart';

/// Token counts reported on assistant messages and `step-finish` parts.
class TokenUsage {
  final int input;
  final int output;
  final int reasoning;
  final int cacheRead;
  final int cacheWrite;

  const TokenUsage({
    this.input = 0,
    this.output = 0,
    this.reasoning = 0,
    this.cacheRead = 0,
    this.cacheWrite = 0,
  });

  static const zero = TokenUsage();

  /// Approximate tokens occupying the context window after this turn.
  int get contextTokens => input + output + reasoning + cacheRead + cacheWrite;

  bool get isEmpty => contextTokens == 0;

  factory TokenUsage.fromJson(Object? raw) {
    final j = asJson(raw);
    final cache = asJson(j['cache']);
    return TokenUsage(
      input: asInt(j['input']),
      output: asInt(j['output']),
      reasoning: asInt(j['reasoning']),
      cacheRead: asInt(cache['read']),
      cacheWrite: asInt(cache['write']),
    );
  }
}

/// `Message` = `UserMessage | AssistantMessage`.
class OcMessage {
  final String id;
  final String sessionId;
  final String role;
  final DateTime? created;
  final DateTime? completed;
  final String? providerId;
  final String? modelId;
  final String? agent;
  final double cost;
  final TokenUsage tokens;
  final String? error;

  /// The error's type, e.g. `MessageAbortedError` when the user stopped the run.
  final String? errorName;

  /// OpenCode's compaction summary (`summary: true`, mode `compaction`): the
  /// whole chat so far squeezed into one message after the context filled up.
  final bool summary;

  const OcMessage({
    required this.id,
    required this.sessionId,
    required this.role,
    this.created,
    this.completed,
    this.providerId,
    this.modelId,
    this.agent,
    this.cost = 0,
    this.tokens = TokenUsage.zero,
    this.error,
    this.errorName,
    this.summary = false,
  });

  /// True when the run was stopped by the user (not a real failure).
  bool get aborted => isAbortError(errorName, error);

  bool get isUser => role == 'user';
  bool get isAssistant => role == 'assistant';

  /// The compaction summary reply (drawn as a folded card, not a long answer).
  bool get isCompaction => isAssistant && (summary || agent == 'compaction');

  factory OcMessage.fromJson(Object? raw) {
    final j = asJson(raw);
    final time = asJson(j['time']);
    final model = asJson(j['model']);
    final err = asJson(j['error']);
    final errData = asJson(err['data']);
    return OcMessage(
      id: asString(j['id']),
      sessionId: asString(j['sessionID']),
      role: asString(j['role'], 'assistant'),
      created: asMillis(time['created']),
      completed: asMillis(time['completed']),
      providerId: asStringOrNull(j['providerID']) ?? asStringOrNull(model['providerID']),
      modelId: asStringOrNull(j['modelID']) ?? asStringOrNull(model['modelID']),
      agent: asStringOrNull(j['agent']) ?? asStringOrNull(j['mode']),
      cost: asDouble(j['cost']),
      tokens: TokenUsage.fromJson(j['tokens']),
      error: err.isEmpty
          ? null
          : (asStringOrNull(errData['message']) ?? asString(err['name'], 'Error')),
      errorName: err.isEmpty ? null : asStringOrNull(err['name']),
      summary: j['summary'] == true,
    );
  }
}

/// A message plus its parts, as returned by `GET /session/:id/message`.
class OcMessageEntry {
  OcMessage info;
  final List<OcPart> parts;

  OcMessageEntry(this.info, [List<OcPart>? parts]) : parts = parts ?? [];

  factory OcMessageEntry.fromJson(Object? raw) {
    final j = asJson(raw);
    return OcMessageEntry(
      OcMessage.fromJson(j['info']),
      asList(j['parts']).map(OcPart.fromJson).toList(),
    );
  }

  void upsertPart(OcPart part) {
    final i = parts.indexWhere((p) => p.id == part.id);
    if (i >= 0) {
      parts[i] = part;
    } else {
      parts.add(part);
    }
  }

  /// The user message OpenCode adds to start a compaction (a `compaction` part).
  bool get isCompactionRequest => info.isUser && parts.any((p) => p.type == 'compaction');

  /// Whether the compaction was started automatically (context overflow).
  bool get compactionAuto {
    for (final p in parts) {
      if (p is OcUnknownPart && p.type == 'compaction') return p.raw['auto'] == true;
    }
    return false;
  }

  String get plainText =>
      parts.whereType<OcTextPart>().where((p) => !p.synthetic).map((p) => p.text).join('\n');
}


/// Whether an error (by its OpenCode name and/or message) means the user
/// stopped the run rather than something going wrong.
bool isAbortError(String? name, String? message) {
  if (name == 'MessageAbortedError' || name == 'AbortError') return true;
  final m = (message ?? '').toLowerCase();
  return m == 'aborted' || m.contains('operation was aborted') || m.contains('messageabortederror');
}
