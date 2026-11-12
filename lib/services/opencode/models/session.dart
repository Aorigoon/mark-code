import 'json_utils.dart';

/// `Session` from the OpenCode SDK types.
class OcSession {
  final String id;
  final String title;
  final String? parentId;
  final String directory;
  final DateTime? created;
  final DateTime? updated;
  final String? revertMessageId;
  final int additions;
  final int deletions;
  final int filesChanged;
  final String? shareUrl;

  const OcSession({
    required this.id,
    required this.title,
    this.parentId,
    this.directory = '',
    this.created,
    this.updated,
    this.revertMessageId,
    this.additions = 0,
    this.deletions = 0,
    this.filesChanged = 0,
    this.shareUrl,
  });

  bool get isChild => parentId != null;

  factory OcSession.fromJson(Object? raw) {
    final j = asJson(raw);
    final time = asJson(j['time']);
    final summary = asJson(j['summary']);
    final revert = asJson(j['revert']);
    return OcSession(
      id: asString(j['id']),
      title: asString(j['title'], 'Untitled'),
      parentId: asStringOrNull(j['parentID']),
      directory: asString(j['directory']),
      created: asMillis(time['created']),
      updated: asMillis(time['updated']),
      revertMessageId: asStringOrNull(revert['messageID']),
      additions: asInt(summary['additions']),
      deletions: asInt(summary['deletions']),
      filesChanged: asInt(summary['files']),
      shareUrl: asStringOrNull(asJson(j['share'])['url']),
    );
  }

  /// The same shape the server sends (read back by [OcSession.fromJson]);
  /// used for the offline chat list cache.
  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'parentID': ?parentId,
        'directory': directory,
        'time': {
          'created': ?created?.millisecondsSinceEpoch,
          'updated': ?updated?.millisecondsSinceEpoch,
        },
        if (revertMessageId != null) 'revert': {'messageID': revertMessageId},
        'summary': {'additions': additions, 'deletions': deletions, 'files': filesChanged},
        if (shareUrl != null) 'share': {'url': shareUrl},
      };
}

enum SessionRunState { idle, busy, retry }

/// `SessionStatus`: `{type: idle}` | `{type: busy}` | `{type: retry, attempt, message, next}`.
class OcSessionStatus {
  final SessionRunState state;
  final int attempt;
  final String? message;

  const OcSessionStatus(this.state, {this.attempt = 0, this.message});

  static const idle = OcSessionStatus(SessionRunState.idle);
  static const busy = OcSessionStatus(SessionRunState.busy);

  bool get isRunning => state != SessionRunState.idle;

  factory OcSessionStatus.fromJson(Object? raw) {
    final j = asJson(raw);
    switch (asString(j['type'])) {
      case 'busy':
        return busy;
      case 'retry':
        return OcSessionStatus(SessionRunState.retry,
            attempt: asInt(j['attempt']), message: asStringOrNull(j['message']));
      default:
        return idle;
    }
  }
}
