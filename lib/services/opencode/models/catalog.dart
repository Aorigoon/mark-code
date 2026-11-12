import '../../../core/brand.dart';
import 'json_utils.dart';

/// `Model` (subset) from the OpenCode SDK types.
class OcModel {
  final String id;
  final String providerId;
  final String name;
  final int contextLimit;
  final int outputLimit;
  final bool reasoning;
  final bool toolCall;

  /// Thinking levels from the catalog (`variants` keys: low, high, max…).
  final List<String> variants;

  const OcModel({
    required this.id,
    required this.providerId,
    required this.name,
    this.contextLimit = 0,
    this.outputLimit = 0,
    this.reasoning = false,
    this.toolCall = true,
    this.variants = const [],
  });

  /// `provider/model` — the format used by `config.model` and command bodies.
  String get ref => '$providerId/$id';

  factory OcModel.fromJson(String providerId, String key, Object? raw) {
    final j = asJson(raw);
    final limit = asJson(j['limit']);
    final caps = asJson(j['capabilities']);
    return OcModel(
      id: asString(j['id'], key),
      providerId: asString(j['providerID'], providerId),
      name: asString(j['name'], key),
      contextLimit: asInt(limit['context']),
      outputLimit: asInt(limit['output']),
      reasoning: asBool(caps['reasoning'], asBool(j['reasoning'])),
      toolCall: asBool(caps['toolcall'], asBool(j['tool_call'], true)),
      variants: _variants(j['variants']),
    );
  }

  static List<String> _variants(Object? raw) {
    if (raw is Map) {
      return [for (final e in raw.entries) if (e.value is! Map || (e.value as Map)['disabled'] != true) e.key.toString()];
    }
    if (raw is List) {
      return [for (final v in raw) if (v is Map && v['id'] != null) v['id'].toString() else if (v is String) v];
    }
    return const [];
  }
}

class OcProvider {
  final String id;
  final String name;
  final List<String> env;
  final List<OcModel> models;

  const OcProvider({required this.id, required this.name, this.env = const [], this.models = const []});

  factory OcProvider.fromJson(Object? raw) {
    final j = asJson(raw);
    final id = asString(j['id']);
    final models = asJson(j['models']).entries.map((e) => OcModel.fromJson(id, e.key, e.value)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return OcProvider(
      id: id,
      name: brandProvider(asString(j['name'], id)),
      env: asList(j['env']).map((e) => e.toString()).toList(),
      models: models,
    );
  }
}

/// Result of `GET /provider` (`all`, `default`, `connected`) or
/// `GET /config/providers` (`providers`, `default`).
class OcProviderCatalog {
  final List<OcProvider> providers;
  final Map<String, String> defaults;
  final Set<String> connected;

  const OcProviderCatalog({this.providers = const [], this.defaults = const {}, this.connected = const {}});

  static const empty = OcProviderCatalog();

  factory OcProviderCatalog.fromJson(Object? raw) {
    final j = asJson(raw);
    final list = asList(j['all'] ?? j['providers']).map(OcProvider.fromJson).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return OcProviderCatalog(
      providers: list,
      defaults: asJson(j['default']).map((k, v) => MapEntry(k, v.toString())),
      connected: asList(j['connected']).map((e) => e.toString()).toSet(),
    );
  }

  OcModel? find(String providerId, String modelId) {
    for (final p in providers) {
      if (p.id != providerId) continue;
      for (final m in p.models) {
        if (m.id == modelId) return m;
      }
    }
    return null;
  }

  OcModel? findRef(String? ref) {
    if (ref == null || !ref.contains('/')) return null;
    final i = ref.indexOf('/');
    return find(ref.substring(0, i), ref.substring(i + 1));
  }
}

/// `Agent` (subset).
class OcAgent {
  final String name;
  final String? description;
  final String mode;
  final bool builtIn;

  const OcAgent({required this.name, this.description, this.mode = 'all', this.builtIn = false});

  bool get isPrimary => mode == 'primary' || mode == 'all';

  factory OcAgent.fromJson(Object? raw) {
    final j = asJson(raw);
    return OcAgent(
      name: asString(j['name']),
      description: (() { final d = asStringOrNull(j['description']); return d == null ? null : brandProse(d); })(),
      mode: asString(j['mode'], 'all'),
      builtIn: asBool(j['builtIn']),
    );
  }
}

/// `Command` (slash command).
class OcCommand {
  final String name;
  final String? description;
  final String? agent;
  final String template;

  const OcCommand({required this.name, this.description, this.agent, this.template = ''});

  factory OcCommand.fromJson(Object? raw) {
    final j = asJson(raw);
    return OcCommand(
      name: asString(j['name']),
      description: asStringOrNull(j['description']),
      agent: asStringOrNull(j['agent']),
      template: asString(j['template']),
    );
  }
}

/// One entry of `GET /mcp` → `{ [name]: MCPStatus }`.
class OcMcpServer {
  final String name;
  final String status;
  final String? error;

  const OcMcpServer({required this.name, required this.status, this.error});

  bool get isConnected => status == 'connected';

  factory OcMcpServer.fromEntry(String name, Object? raw) {
    final j = asJson(raw);
    return OcMcpServer(name: name, status: asString(j['status'], 'unknown'), error: asStringOrNull(j['error']));
  }
}

/// `FileDiff` from `GET /session/:id/diff`.
class OcFileDiff {
  final String file;
  final String before;
  final String after;
  final int additions;
  final int deletions;

  const OcFileDiff({required this.file, this.before = '', this.after = '', this.additions = 0, this.deletions = 0});

  factory OcFileDiff.fromJson(Object? raw) {
    final j = asJson(raw);
    return OcFileDiff(
      file: asString(j['file']),
      before: asString(j['before']),
      after: asString(j['after']),
      additions: asInt(j['additions']),
      deletions: asInt(j['deletions']),
    );
  }
}

/// `Permission` request raised by a tool (event `permission.updated`).
class OcPermission {
  final String id;
  final String type;
  final String sessionId;
  final String title;
  final String? pattern;

  const OcPermission({required this.id, required this.type, required this.sessionId, required this.title, this.pattern});

  factory OcPermission.fromJson(Object? raw) {
    final j = asJson(raw);
    final p = j['pattern'];
    return OcPermission(
      id: asString(j['id']),
      type: asString(j['type']),
      sessionId: asString(j['sessionID']),
      title: asString(j['title'], 'Permission needed'),
      pattern: p is List ? p.join(', ') : asStringOrNull(p),
    );
  }
}

/// A raw bus event from `GET /event`: `{type, properties}`.
class OcEvent {
  final String type;
  final Json properties;
  const OcEvent(this.type, this.properties);

  factory OcEvent.fromJson(Object? raw) {
    final j = asJson(raw);
    // `/global/event` wraps events as {directory, payload}; unwrap if present.
    final inner = j.containsKey('payload') ? asJson(j['payload']) : j;
    return OcEvent(asString(inner['type']), asJson(inner['properties']));
  }
}
