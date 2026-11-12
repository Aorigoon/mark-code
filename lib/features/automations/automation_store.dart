import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/native_bridge.dart';
import '../schedule/schedule_store.dart' show ScheduledTask, ScheduleKind;

/// Alarm ids of automations carry this prefix so the background runner can
/// tell them apart from scheduled tasks (same native alarm + service).
const kAutoAlarmPrefix = 'auto:';

/// Id of the trigger tile in [Automation.edges].
const kTriggerId = 'trigger';

/// What starts an automation.
/// `app`: every few hours an agent checks an MCP server or a connected
/// account ([AutoTrigger.source]) for [AutoTrigger.watch]; the automation
/// runs only when it finds something new, and gets what it found.
/// `webhook`: anything POSTed to `https://ntfy.sh/<topic>` (a website form,
/// a support chat, Zapier) starts a run with that message as input; the
/// final answer goes back to `https://ntfy.sh/<topic>-reply`.
/// `after`: starts when another automation ([AutoTrigger.source] = its id)
/// finishes, with that run's final answer as input.
enum AutoTriggerKind { manual, once, daily, weekly, monthly, interval, app, webhook, after }

/// Public relay for webhook triggers (no account, no server of our own).
const kWebhookRelay = 'https://ntfy.sh';

class AutoTrigger {
  final AutoTriggerKind kind;

  /// Date+time for once, time of day for daily/weekly, first run for interval.
  final DateTime at;
  final Set<int> weekdays;
  final int everyHours;

  /// For [AutoTriggerKind.app]: the MCP server or account name, and what to
  /// look for there.
  final String? source;
  final String watch;

  const AutoTrigger({
    required this.kind,
    required this.at,
    this.weekdays = const {},
    this.everyHours = 6,
    this.source,
    this.watch = '',
  });

  static AutoTrigger manual() => AutoTrigger(kind: AutoTriggerKind.manual, at: DateTime.now());

  AutoTrigger copyWith({AutoTriggerKind? kind, DateTime? at, Set<int>? weekdays, int? everyHours, String? source, String? watch}) =>
      AutoTrigger(
        kind: kind ?? this.kind,
        at: at ?? this.at,
        weekdays: weekdays ?? this.weekdays,
        everyHours: everyHours ?? this.everyHours,
        source: source ?? this.source,
        watch: watch ?? this.watch,
      );

  Map<String, Object?> toJson() => {
        'kind': kind.name,
        'at': at.millisecondsSinceEpoch,
        'weekdays': weekdays.toList()..sort(),
        'everyHours': everyHours,
        if (source != null) 'source': source,
        if (watch.isNotEmpty) 'watch': watch,
      };

  factory AutoTrigger.fromJson(Map<String, Object?> j) => AutoTrigger(
        kind: AutoTriggerKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => AutoTriggerKind.manual),
        at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
        weekdays: {for (final d in (j['weekdays'] as List?) ?? const []) (d as num).toInt()},
        everyHours: ((j['everyHours'] as num?)?.toInt() ?? 6).clamp(1, 168),
        source: j['source'] as String?,
        watch: '${j['watch'] ?? ''}',
      );

  /// Next start strictly after [from], or null (manual, or a past once).
  DateTime? nextFire(DateTime from, {DateTime? lastStart}) {
    switch (kind) {
      case AutoTriggerKind.manual:
      case AutoTriggerKind.after:
        return null;
      case AutoTriggerKind.webhook:
        // Checked every 15 minutes in the background (Android's floor);
        // while Mark is open it is checked every few seconds.
        return from.add(const Duration(minutes: 15));
      case AutoTriggerKind.monthly:
        DateTime on(int y, int m) {
          final last = DateTime(y, m + 1, 0).day;
          return DateTime(y, m, at.day.clamp(1, last), at.hour, at.minute);
        }
        var c = on(from.year, from.month);
        if (!c.isAfter(from)) c = on(from.year, from.month + 1);
        return c;
      case AutoTriggerKind.interval:
      case AutoTriggerKind.app:
        if (at.isAfter(from)) return at;
        final step = Duration(hours: everyHours);
        final n = from.difference(at).inMinutes ~/ step.inMinutes + 1;
        return at.add(step * n);
      case AutoTriggerKind.once:
      case AutoTriggerKind.daily:
      case AutoTriggerKind.weekly:
        final t = ScheduledTask(
          id: '',
          title: '',
          prompt: '',
          kind: switch (kind) {
            AutoTriggerKind.daily => ScheduleKind.daily,
            AutoTriggerKind.weekly => ScheduleKind.weekly,
            _ => ScheduleKind.once,
          },
          at: at,
          weekdays: weekdays,
          created: at,
        );
        if (kind == AutoTriggerKind.once && lastStart != null && !lastStart.isBefore(at)) return null;
        return t.nextFire(from);
    }
  }

  String get label {
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(at.hour)}:${two(at.minute)}';
    switch (kind) {
      case AutoTriggerKind.manual:
        return 'Run once';
      case AutoTriggerKind.once:
        return 'Once · ${at.day}/${at.month} $time';
      case AutoTriggerKind.daily:
        return 'Every day · $time';
      case AutoTriggerKind.weekly:
        final days = (weekdays.toList()..sort()).map((d) => ScheduledTask.dayNames[d - 1]).join(', ');
        return '${days.isEmpty ? 'No days' : days} · $time';
      case AutoTriggerKind.monthly:
        return 'Monthly · day ${at.day} · $time';
      case AutoTriggerKind.interval:
        return 'Every $everyHours h';
      case AutoTriggerKind.app:
        return '${source ?? 'App'} · every $everyHours h';
      case AutoTriggerKind.webhook:
        return 'Webhook';
      case AutoTriggerKind.after:
        return 'After another automation';
    }
  }

  /// The webhook URL a website posts to (null before a topic is made).
  String? get webhookUrl => kind == AutoTriggerKind.webhook && (source ?? '').isNotEmpty ? '$kWebhookRelay/$source' : null;
  String? get webhookReplyUrl => webhookUrl == null ? null : '$webhookUrl-reply';

  /// A fresh unguessable topic for a webhook trigger.
  static String newTopic() {
    const abc = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final r = Random.secure();
    return 'mark-${List.generate(22, (_) => abc[r.nextInt(abc.length)]).join()}';
  }
}

/// Look of an agent tile: icon and its pastel tint.
class AgentLook {
  final String key;
  final IconData icon;
  final Color tint;
  final String label;
  const AgentLook(this.key, this.icon, this.tint, this.label);

  static const all = [
    AgentLook('bot', Icons.psychology_alt_outlined, Color(0xFF9AA7FF), 'Agent'),
    AgentLook('research', Icons.manage_search_rounded, Color(0xFF7DD3FC), 'Research'),
    AgentLook('video', Icons.video_library_outlined, Color(0xFFFCA5A5), 'Video'),
    AgentLook('upload', Icons.publish_rounded, Color(0xFF86EFAC), 'Upload'),
    AgentLook('code', Icons.terminal_rounded, Color(0xFFC4B5FD), 'Code'),
    AgentLook('write', Icons.description_outlined, Color(0xFFFDE68A), 'Write'),
    AgentLook('web', Icons.language_rounded, Color(0xFF5EEAD4), 'Browser'),
    AgentLook('mail', Icons.alternate_email_rounded, Color(0xFFF9A8D4), 'Mail'),
    AgentLook('data', Icons.query_stats_rounded, Color(0xFFFDBA74), 'Data'),
  ];

  /// Picks a look from the job's words.
  static String guess(String job) {
    final t = job.toLowerCase();
    bool has(List<String> w) => w.any(t.contains);
    if (has(['video', 'youtube', 'short', 'reel', 'ffmpeg', 'clip'])) return 'video';
    if (has(['upload', 'publish', 'post ', 'tweet', 'instagram'])) return 'upload';
    if (has(['email', 'mail', 'inbox', 'gmail'])) return 'mail';
    if (has(['github', 'repo', 'code', 'build', 'deploy', 'script'])) return 'code';
    if (has(['browser', 'website', 'login', 'log in', 'click'])) return 'web';
    if (has(['price', 'stock', 'data', 'chart', 'sheet', 'crypto'])) return 'data';
    if (has(['research', 'search', 'find', 'trend', 'news'])) return 'research';
    if (has(['write', 'digest', 'report', 'summary', 'summar', 'blog'])) return 'write';
    return 'bot';
  }

  /// A short name from the job's first words.
  /// True when the agent still has an automatic name (the default, or the
  /// one made from its job), so a new job may rename it.
  static bool autoNamed(AutoNode n) {
    final name = n.name.trim();
    return name.isEmpty || name == 'New agent' || name == 'Agent' || name == nameFor(n.instruction);
  }

  static String nameFor(String job) {
    final words = job
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(4)
        .toList();
    if (words.isEmpty) return 'Agent';
    var n = words.join(' ');
    if (n.length > 26) n = '${n.substring(0, 26).trimRight()}…';
    return n[0].toUpperCase() + n.substring(1);
  }

  static AgentLook of(String? key) => all.firstWhere((l) => l.key == key, orElse: () => all.first);
}

/// A group of engine tools an agent may use, switched on/off per agent.
class AgentToolGroup {
  final String key;
  final String label;
  final String hint;
  final IconData icon;
  final List<String> tools;
  const AgentToolGroup(this.key, this.label, this.hint, this.icon, this.tools);

  static const all = [
    AgentToolGroup('terminal', 'Terminal', 'Run commands, install tools', Icons.terminal_rounded, ['bash']),
    AgentToolGroup('files', 'Files', 'Read and edit files', Icons.folder_open_rounded,
        ['read', 'write', 'edit', 'glob', 'grep', 'list', 'patch']),
    AgentToolGroup('web', 'Web search', 'Search and read pages', Icons.travel_explore_rounded,
        ['webfetch', 'websearch', 'wikipedia']),
    AgentToolGroup('browser', 'Browser', 'Open sites, log in, click', Icons.open_in_browser_rounded, ['browser']),
    AgentToolGroup('secrets', 'Keys & logins', 'Ask for API keys, accounts', Icons.key_rounded,
        ['request_secret', 'verify_prompt', 'capture_secret']),
    AgentToolGroup('helpers', 'Helpers', 'Start sub-agents', Icons.hub_outlined, ['task']),
    AgentToolGroup('send', 'Send files', 'Share results to chat', Icons.ios_share_rounded, ['send_file']),
  ];

  /// OpenCode `tools` map for the groups switched off.
  static Map<String, bool>? disabledMap(Set<String> off) {
    if (off.isEmpty) return null;
    return {
      for (final g in all)
        if (off.contains(g.key))
          for (final t in g.tools) t: false,
    };
  }
}

/// One agent in an automation: its own chat, model and instructions.
class AutoNode {
  final String id;
  final String name;
  final String instruction;
  final String look;
  final String? model;
  final String? variant;
  final String? sessionId;
  final double x, y;

  /// True until the agent's chat has asked the user for what it needs.
  final bool setupPending;

  /// [AgentToolGroup] keys switched off for this agent.
  final Set<String> toolsOff;

  /// 'agent' (does one job) or 'manager' (gets every other agent's result,
  /// checks and combines them, and delivers the final answer to the user).
  final String role;

  /// How this agent's final answer reaches the user: 'notify' (a phone
  /// notification), 'summary' (a summary card in its chat and the run
  /// history), 'webhook' (posted back to the webhook trigger's reply topic).
  final Set<String> deliver;

  /// What the agent knows: website links to read and notes. It scrapes the
  /// sites into the automation folder during setup and answers from them.
  final String knowledge;

  /// Tile colour index into [AutoNode.palette]; null picks one from the id.
  final int? color;

  bool get isManager => role == 'manager';

  static const palette = <int>[
    0xFF7C6CF6, 0xFF3BA8F5, 0xFF2FBF8F, 0xFFF5A524, 0xFFF0607A, 0xFFB46CF6, 0xFF35C6C9, 0xFFE8774A,
  ];

  /// The tile colour: the chosen one, gold for a manager, else from the id.
  int get colorValue {
    if (color != null) return palette[color! % palette.length];
    if (isManager) return 0xFFF5A524;
    var h = 0;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return palette[h % palette.length];
  }

  const AutoNode({
    required this.id,
    required this.name,
    required this.instruction,
    this.look = 'bot',
    this.model,
    this.variant,
    this.sessionId,
    required this.x,
    required this.y,
    this.setupPending = false,
    this.toolsOff = const {},
    this.role = 'agent',
    this.deliver = const {},
    this.knowledge = '',
    this.color,
  });

  AutoNode copyWith({
    String? name,
    String? instruction,
    String? look,
    String? model,
    bool clearModel = false,
    String? variant,
    bool clearVariant = false,
    String? sessionId,
    double? x,
    double? y,
    bool? setupPending,
    Set<String>? toolsOff,
    String? role,
    Set<String>? deliver,
    String? knowledge,
    int? color,
  }) =>
      AutoNode(
        id: id,
        name: name ?? this.name,
        instruction: instruction ?? this.instruction,
        look: look ?? this.look,
        model: clearModel ? null : (model ?? this.model),
        variant: (clearModel || clearVariant) ? null : (variant ?? this.variant),
        sessionId: sessionId ?? this.sessionId,
        x: x ?? this.x,
        y: y ?? this.y,
        setupPending: setupPending ?? this.setupPending,
        toolsOff: toolsOff ?? this.toolsOff,
        role: role ?? this.role,
        deliver: deliver ?? this.deliver,
        knowledge: knowledge ?? this.knowledge,
        color: color ?? this.color,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'instruction': instruction,
        'look': look,
        if (model != null) 'model': model,
        if (variant != null) 'variant': variant,
        if (sessionId != null) 'sessionId': sessionId,
        'x': x,
        'y': y,
        if (setupPending) 'setupPending': true,
        if (toolsOff.isNotEmpty) 'toolsOff': toolsOff.toList()..sort(),
        if (role != 'agent') 'role': role,
        if (deliver.isNotEmpty) 'deliver': deliver.toList()..sort(),
        if (knowledge.isNotEmpty) 'knowledge': knowledge,
        if (color != null) 'color': color,
      };

  factory AutoNode.fromJson(Map<String, Object?> j) => AutoNode(
        id: '${j['id']}',
        name: '${j['name'] ?? 'Agent'}',
        instruction: '${j['instruction'] ?? ''}',
        look: '${j['look'] ?? 'bot'}',
        model: j['model'] as String?,
        variant: j['variant'] as String?,
        sessionId: j['sessionId'] as String?,
        x: (j['x'] as num?)?.toDouble() ?? 0,
        y: (j['y'] as num?)?.toDouble() ?? 0,
        setupPending: j['setupPending'] == true,
        toolsOff: {for (final t in (j['toolsOff'] as List?) ?? const []) '$t'},
        role: j['role'] == 'manager' ? 'manager' : 'agent',
        deliver: {for (final t in (j['deliver'] as List?) ?? const []) '$t'},
        knowledge: '${j['knowledge'] ?? ''}',
        color: (j['color'] as num?)?.toInt(),
      );
}

class AutoEdge {
  final String from, to;
  const AutoEdge(this.from, this.to);
  Map<String, Object?> toJson() => {'from': from, 'to': to};
  factory AutoEdge.fromJson(Map<String, Object?> j) => AutoEdge('${j['from']}', '${j['to']}');
  @override
  bool operator ==(Object other) => other is AutoEdge && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
}

/// A graph of agents started by one trigger. Agents whose inputs are ready
/// run at the same time; each passes its final reply to the agents after it.
class Automation {
  final String id;
  final String title;
  final bool enabled;
  final AutoTrigger trigger;
  final List<AutoNode> nodes;
  final List<AutoEdge> edges;
  final String? projectDir;
  final DateTime created;
  final double triggerX, triggerY;

  /// "Build with AI" chats of this automation, newest last. They stay out
  /// of the main chat list.
  final List<String> chats;

  const Automation({
    required this.id,
    required this.title,
    this.enabled = true,
    required this.trigger,
    this.nodes = const [],
    this.edges = const [],
    this.projectDir,
    required this.created,
    this.triggerX = 60,
    this.triggerY = 260,
    this.chats = const [],
  });

  Automation copyWith({
    String? title,
    bool? enabled,
    AutoTrigger? trigger,
    List<AutoNode>? nodes,
    List<AutoEdge>? edges,
    double? triggerX,
    double? triggerY,
    List<String>? chats,
  }) =>
      Automation(
        id: id,
        title: title ?? this.title,
        enabled: enabled ?? this.enabled,
        trigger: trigger ?? this.trigger,
        nodes: nodes ?? this.nodes,
        edges: edges ?? this.edges,
        projectDir: projectDir,
        created: created,
        triggerX: triggerX ?? this.triggerX,
        triggerY: triggerY ?? this.triggerY,
        chats: chats ?? this.chats,
      );

  AutoNode? node(String id) => nodes.where((n) => n.id == id).firstOrNull;

  /// Agents that feed [id] (the trigger is not an agent).
  List<String> parentsOf(String id) => [
        for (final e in edges)
          if (e.to == id && e.from != kTriggerId && node(e.from) != null) e.from,
      ];

  /// What an agent waits for: its links, and for a Manager every agent that
  /// is not a manager (it collects all of them, linked or not).
  List<String> inputsOf(String id) {
    final n = node(id);
    final out = parentsOf(id);
    if (n != null && n.isManager) {
      for (final o in nodes) {
        if (!o.isManager && o.id != id && !out.contains(o.id)) out.add(o.id);
      }
    }
    return out;
  }

  /// The agents whose answer is the automation's result: the Manager(s),
  /// else every agent nothing comes after.
  List<AutoNode> get finalNodes {
    final m = nodes.where((n) => n.isManager).toList();
    if (m.isNotEmpty) return m;
    return nodes.where((n) => edges.every((e) => e.from != n.id)).toList();
  }

  Automation withNode(AutoNode n) {
    final list = [...nodes];
    final i = list.indexWhere((x) => x.id == n.id);
    if (i >= 0) {
      list[i] = n;
    } else {
      list.add(n);
    }
    return copyWith(nodes: list);
  }

  Automation withoutNode(String id) => copyWith(
        nodes: nodes.where((n) => n.id != id).toList(),
        edges: edges.where((e) => e.from != id && e.to != id).toList(),
      );

  Automation link(String from, String to) {
    if (from == to || edges.contains(AutoEdge(from, to)) || _reaches(to, from)) return this;
    return copyWith(edges: [...edges, AutoEdge(from, to)]);
  }

  /// True when [to] is reachable from [from] (a new edge back would loop).
  bool _reaches(String from, String to) {
    final seen = <String>{};
    final stack = [from];
    while (stack.isNotEmpty) {
      final c = stack.removeLast();
      if (c == to) return true;
      if (!seen.add(c)) continue;
      for (final e in edges) {
        if (e.from == c) stack.add(e.to);
      }
    }
    return false;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'enabled': enabled,
        'trigger': trigger.toJson(),
        'nodes': [for (final n in nodes) n.toJson()],
        'edges': [for (final e in edges) e.toJson()],
        if (projectDir != null) 'projectDir': projectDir,
        'created': created.millisecondsSinceEpoch,
        'tx': triggerX,
        'ty': triggerY,
        if (chats.isNotEmpty) 'chats': chats,
      };

  factory Automation.fromJson(Map<String, Object?> j) => Automation(
        id: '${j['id']}',
        title: '${j['title'] ?? 'Automation'}',
        enabled: j['enabled'] != false,
        trigger: j['trigger'] is Map
            ? AutoTrigger.fromJson((j['trigger'] as Map).cast<String, Object?>())
            : AutoTrigger.manual(),
        nodes: [
          for (final n in (j['nodes'] as List?) ?? const []) AutoNode.fromJson((n as Map).cast<String, Object?>()),
        ],
        edges: [
          for (final e in (j['edges'] as List?) ?? const []) AutoEdge.fromJson((e as Map).cast<String, Object?>()),
        ],
        projectDir: j['projectDir'] as String?,
        created: DateTime.fromMillisecondsSinceEpoch((j['created'] as num?)?.toInt() ?? 0),
        triggerX: (j['tx'] as num?)?.toDouble() ?? 60,
        triggerY: (j['ty'] as num?)?.toDouble() ?? 260,
        chats: [for (final c in (j['chats'] as List?) ?? const []) '$c'],
      );

  /// Nothing set up yet: no agents and no trigger of its own.
  bool get isEmpty => nodes.isEmpty;

  static String newId() => 'a${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
  static String newNodeId() => 'n${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
}

/// One agent's part of a run: `waiting`, `running`, `done`, `error`,
/// `timeout` or `skipped`.
class NodeRun {
  final String status;
  final DateTime? startedAt, finishedAt;
  final String? sessionId, summary, reply;
  const NodeRun({required this.status, this.startedAt, this.finishedAt, this.sessionId, this.summary, this.reply});

  Map<String, Object?> toJson() => {
        'status': status,
        'startedAt': startedAt?.millisecondsSinceEpoch,
        'finishedAt': finishedAt?.millisecondsSinceEpoch,
        if (sessionId != null) 'sessionId': sessionId,
        if (summary != null) 'summary': summary,
        if (reply != null) 'reply': reply,
      };

  factory NodeRun.fromJson(Map<String, Object?> j) {
    DateTime? t(Object? v) => v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
    return NodeRun(
      status: '${j['status'] ?? 'done'}',
      startedAt: t(j['startedAt']),
      finishedAt: t(j['finishedAt']),
      sessionId: j['sessionId'] as String?,
      summary: j['summary'] as String?,
      reply: j['reply'] as String?,
    );
  }
}

/// One run of a whole automation.
class AutoRun {
  /// `running`, `done`, `error` (some agent failed) or `interrupted`.
  final String status;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final Map<String, NodeRun> nodes;

  /// `manual`, `schedule` or `chat`.
  final String source;

  const AutoRun({required this.status, required this.startedAt, this.finishedAt, this.nodes = const {}, this.source = 'manual'});

  AutoRun copyWith({String? status, DateTime? finishedAt, Map<String, NodeRun>? nodes}) => AutoRun(
        status: status ?? this.status,
        startedAt: startedAt,
        finishedAt: finishedAt ?? this.finishedAt,
        nodes: nodes ?? this.nodes,
        source: source,
      );

  /// A run left `running` by a killed process.
  String get effectiveStatus =>
      status == 'running' && DateTime.now().difference(startedAt) > const Duration(hours: 3) ? 'interrupted' : status;

  Map<String, Object?> toJson() => {
        'status': status,
        'startedAt': startedAt.millisecondsSinceEpoch,
        'finishedAt': finishedAt?.millisecondsSinceEpoch,
        'source': source,
        'nodes': {for (final e in nodes.entries) e.key: e.value.toJson()},
      };

  factory AutoRun.fromJson(Map<String, Object?> j) => AutoRun(
        status: '${j['status'] ?? 'done'}',
        startedAt: DateTime.fromMillisecondsSinceEpoch((j['startedAt'] as num?)?.toInt() ?? 0),
        finishedAt: j['finishedAt'] is num ? DateTime.fromMillisecondsSinceEpoch((j['finishedAt'] as num).toInt()) : null,
        source: '${j['source'] ?? 'manual'}',
        nodes: {
          for (final e in ((j['nodes'] as Map?) ?? const {}).entries)
            '${e.key}': NodeRun.fromJson((e.value as Map).cast<String, Object?>()),
        },
      );
}

/// Automations in shared_preferences, same split as [ScheduleStore]: the
/// list is written by the UI, run history by whoever runs it (the UI for
/// Run once, the background runner for alarms). Always [reload] first.
class AutomationStore extends ChangeNotifier {
  AutomationStore._();
  static final instance = AutomationStore._();

  static const _kList = 'mui.auto.list';
  static const _kHistoryPrefix = 'mui.auto.history.';
  static const historyCap = 60;

  List<Automation> items = [];
  Map<String, List<AutoRun>> history = {};
  bool loaded = false;
  String? _lastRaw;

  /// Receives every session that belongs to an automation, to keep agent
  /// chats out of the main chat list (see app_hooks).
  static void Function(Set<String> ids)? onSessionIds;

  static Future<SharedPreferences> _prefs() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p;
  }

  Future<void> reload() async {
    final p = await _prefs();
    final keys = p.getKeys().where((k) => k.startsWith('mui.auto.')).toList()..sort();
    final raw = keys.map((k) => '$k=${p.get(k)}').join('\u0000');
    if (loaded && raw == _lastRaw) return;
    _lastRaw = raw;
    items = readList(p);
    history = {for (final a in items) a.id: readHistory(p, a.id)};
    loaded = true;
    onSessionIds?.call(sessionIds);
    notifyListeners();
  }

  Set<String> get sessionIds => {
        for (final a in items) ...a.chats,
        for (final a in items)
          for (final n in a.nodes) ?n.sessionId,
        for (final h in history.values)
          for (final r in h)
            for (final n in r.nodes.values) ?n.sessionId,
      };

  Automation? byId(String id) => items.where((a) => a.id == id).firstOrNull;

  AutoRun? lastRun(String id) => history[id]?.lastOrNull;

  /// The chat of [n]: its own, else the one its latest run used.
  String? sessionOf(String automationId, AutoNode n) {
    if (n.sessionId != null) return n.sessionId;
    for (final r in (history[automationId] ?? const <AutoRun>[]).reversed) {
      final s = r.nodes[n.id]?.sessionId;
      if (s != null) return s;
    }
    return null;
  }

  static List<Automation> readList(SharedPreferences p) {
    try {
      final raw = p.getString(_kList);
      if (raw == null) return [];
      return [for (final j in jsonDecode(raw) as List) Automation.fromJson((j as Map).cast<String, Object?>())];
    } catch (_) {
      return [];
    }
  }

  static List<AutoRun> readHistory(SharedPreferences p, String id) {
    try {
      final raw = p.getString('$_kHistoryPrefix$id');
      if (raw == null) return [];
      return [for (final j in jsonDecode(raw) as List) AutoRun.fromJson((j as Map).cast<String, Object?>())];
    } catch (_) {
      return [];
    }
  }

  static Future<Automation?> load(String id) async =>
      readList(await _prefs()).where((a) => a.id == id).firstOrNull;

  static Future<List<Automation>> loadAll() async => readList(await _prefs());

  static Future<List<AutoRun>> loadHistory(String id) async => readHistory(await _prefs(), id);

  /// Runner side: saves [run], replacing the record with the same start.
  static Future<void> writeRun(String id, AutoRun run) async {
    final p = await _prefs();
    final list = readHistory(p, id);
    final ms = run.startedAt.millisecondsSinceEpoch;
    final i = list.indexWhere((r) => r.startedAt.millisecondsSinceEpoch == ms);
    if (i >= 0) {
      list[i] = run;
    } else {
      list.add(run);
    }
    while (list.length > historyCap) {
      list.removeAt(0);
    }
    await p.setString('$_kHistoryPrefix$id', jsonEncode([for (final r in list) r.toJson()]));
  }

  Future<void> upsert(Automation a) async {
    await reload();
    final i = items.indexWhere((x) => x.id == a.id);
    if (i >= 0) {
      items[i] = a;
    } else {
      items.add(a);
    }
    final p = await _prefs();
    await p.setString(_kList, jsonEncode([for (final x in items) x.toJson()]));
    _lastRaw = null;
    await register(a);
    onSessionIds?.call(sessionIds);
    notifyListeners();
  }

  Future<void> delete(String id) async {
    await reload();
    items.removeWhere((a) => a.id == id);
    history.remove(id);
    final p = await _prefs();
    await p.setString(_kList, jsonEncode([for (final x in items) x.toJson()]));
    await p.remove('$_kHistoryPrefix$id');
    _lastRaw = null;
    await NativeBridge.cancelAlarm('$kAutoAlarmPrefix$id').catchError((_) {});
    notifyListeners();
  }

  /// Sets (or cancels) the automation's alarm.
  Future<DateTime?> register(Automation a) async {
    final next = a.enabled && a.nodes.isNotEmpty
        ? a.trigger.nextFire(DateTime.now(), lastStart: lastRun(a.id)?.startedAt)
        : null;
    try {
      if (next == null) {
        await NativeBridge.cancelAlarm('$kAutoAlarmPrefix${a.id}');
      } else {
        await NativeBridge.setAlarm('$kAutoAlarmPrefix${a.id}', next, a.title);
      }
    } catch (_) {}
    return next;
  }

  Future<void> registerAll() async {
    await reload();
    for (final a in items) {
      await register(a);
    }
  }

  @visibleForTesting
  void debugSet(List<Automation> list, [Map<String, List<AutoRun>> runs = const {}]) {
    items = list;
    history = {...runs};
    loaded = true;
    notifyListeners();
  }
}
