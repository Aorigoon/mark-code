import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../../../services/workspace_service.dart';
import '../../../services/opencode/models/part.dart';
import '../../mcp/mcp_service.dart';
import '../../skills/skill_repository.dart';
import '../composer/token_controller.dart';
import '../state/agent_controller.dart';

String _k(int n) => _kRaw(n).replaceAll('.0K', 'K').replaceAll('.0M', 'M');

String _kRaw(int n) => n >= 1000000
    ? '${(n / 1000000).toStringAsFixed(n >= 10000000 ? 0 : 1)}M'
    : n >= 1000
        ? '${(n / 1000).toStringAsFixed(1)}K'
        : '$n';

/// Small ring next to the mic: how full the chat's context window is.
class ContextRing extends StatelessWidget {
  final int used;
  final int limit;
  final VoidCallback onTap;
  const ContextRing({super.key, required this.used, required this.limit, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0.0;
    return Tooltip(
      message: 'Context window',
      child: Material(
        type: MaterialType.transparency,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Center(
              child: SizedBox(
                width: 19,
                height: 19,
                child: CustomPaint(painter: _RingPainter(r, AppColors.textPrimary)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double v;
  final Color color;
  _RingPainter(this.v, this.color);

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect.deflate(1.1), 0, math.pi * 2, false, p..color = color.withValues(alpha: 0.25));
    // Always show a small arc so the button reads as a ring, not a circle.
    final sweep = math.max(v, 0.04) * math.pi * 2;
    canvas.drawArc(rect.deflate(1.1), -math.pi / 2, sweep, false, p..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.color != color;
}

/// The sheet: context used, split into messages, MCP tools, system tools,
/// system prompt, skills and meta context, plus how many tools are loaded.
///
/// [modelId] lets the sheet find the window size on models.dev when the
/// engine's catalog does not carry one (custom or free providers).
Future<void> showContextSheet(BuildContext context,
        {required int used, required int limit, String? modelId, String? sessionId}) =>
    showMuiSheet<void>(
      context,
      maxHeightFactor: 0.8,
      builder: (_) => _ContextSheet(used: used, limit: limit, modelId: modelId, sessionId: sessionId),
    );

/// Mark tools this chat carries: TOOL.md files the AI read (or listed) with
/// `mark_tools`, and tools the user picked (sent along hidden). Tokens are
/// ~4 characters each.
({int tokens, List<String> names}) chatToolUsage(Iterable<OcPart> parts) {
  var chars = 0;
  final names = <String>{};
  final open = RegExp(r'<mark-tool name="([^"]+)"');
  for (final p in parts) {
    if (p is OcToolPart && (p.tool == 'mark_tools' || p.tool.endsWith('_mark_tools'))) {
      chars += jsonEncode(p.input).length + (p.output?.length ?? 0);
      final n = p.input['name'];
      final a = '${p.input['action'] ?? ''}';
      if (n is String && n.isNotEmpty && (a == 'read' || a == 'create')) names.add(n);
    } else if (p is OcTextPart && p.synthetic && p.text.contains('<mark-tool ')) {
      chars += p.text.length;
      for (final m in open.allMatches(p.text)) {
        names.add(m.group(1)!);
      }
    }
  }
  return (tokens: chars ~/ 4, names: names.toList()..sort());
}

/// Context window sizes found on models.dev, by model id (cached per run).
final Map<String, int> _limitCache = {};

Future<int> _lookupLimit(String? modelId) async {
  if (modelId == null || modelId.isEmpty) return 0;
  final key = modelId.toLowerCase();
  if (_limitCache.containsKey(key)) return _limitCache[key]!;
  var best = 0;
  try {
    final r = await http.get(Uri.parse('https://models.dev/api.json')).timeout(const Duration(seconds: 6));
    if (r.statusCode == 200) {
      final all = jsonDecode(r.body) as Map<String, dynamic>;
      final bare = key.split('/').last.replaceAll(RegExp(r'[:@].*$'), '').replaceAll(RegExp(r'-free$'), '');
      for (final p in all.values) {
        final models = (p is Map ? p['models'] : null);
        if (models is! Map) continue;
        for (final e in models.entries) {
          final id = e.key.toString().toLowerCase();
          if (id != key && id.split('/').last != bare && id.split('/').last.replaceAll(RegExp(r'-free$'), '') != bare) continue;
          final v = e.value;
          final lm = v is Map ? v['limit'] : null;
          final lim = lm is Map ? lm['context'] : null;
          if (lim is num && lim > best) best = lim.toInt();
        }
      }
    }
  } catch (_) {}
  if (best > 0) _limitCache[key] = best;
  return best;
}

/// Screenshot tests only: fixed tool / MCP / skill counts.
@visibleForTesting
({int system, int mcp, int skills, int agents})? contextSheetDebugCounts;

/// Screenshot tests only: tools the chat used.
@visibleForTesting
({int tokens, List<String> names})? contextSheetDebugTools;

class _Split {
  final int messages, mcp, system, prompt, skills, agents, meta, limit;
  final int tools;
  final List<String> toolNames;
  const _Split(this.messages, this.mcp, this.system, this.prompt, this.skills, this.agents, this.meta, this.limit,
      {this.tools = 0, this.toolNames = const []});
  int get total => messages + mcp + system + prompt + skills + agents + meta + tools;
}

class _ContextSheet extends StatefulWidget {
  final int used;
  final int limit;
  final String? modelId;
  final String? sessionId;
  const _ContextSheet({required this.used, required this.limit, this.modelId, this.sessionId});
  @override
  State<_ContextSheet> createState() => _ContextSheetState();
}

class _ContextSheetState extends State<_ContextSheet> {
  late final Future<_Split> _split = _load();

  // Rough token cost per tool definition sent to the model.
  static const _perSystemTool = 450;
  static const _perMcpTool = 500;

  Future<_Split> _load() async {
    final dbg = contextSheetDebugCounts;
    if (dbg != null && widget.used <= 0) return _Split(0, 0, 0, 0, 0, 0, 0, widget.limit);
    if (dbg != null) {
      final mcpTok = dbg.mcp * _perMcpTool, sysTok = dbg.system * _perSystemTool, sk = dbg.skills * 60;
      final ag = dbg.agents * 45;
      final tu = contextSheetDebugTools ?? (tokens: 0, names: const <String>[]);
      return _Split(math.max(0, widget.used - mcpTok - sysTok - 3200 - sk - ag - 40 - tu.tokens), mcpTok, sysTok, 3200, sk,
          ag, 40, widget.limit, tools: tu.tokens, toolNames: tu.names);
    }
    var toolIds = <String>[];
    try {
      final r = await http
          .get(AgentController.instance.client.uri('/experimental/tool/ids'))
          .timeout(const Duration(seconds: 4));
      if (r.statusCode == 200) toolIds = (jsonDecode(r.body) as List).map((e) => '$e').toList();
    } catch (_) {}
    var mcpNames = <String>[];
    try {
      mcpNames = (await McpService.list().timeout(const Duration(seconds: 3))).where((e) => e.enabled).map((e) => e.name).toList();
    } catch (_) {}
    bool isMcp(String t) => mcpNames.any((n) => t.startsWith('${n}_'));
    final mcpTools = toolIds.where(isMcp).length;
    final systemTools = toolIds.isEmpty ? 14 : toolIds.length - mcpTools;
    // Real size of the tool definitions the model gets (description + JSON
    // schema, ~4 chars a token). Falls back to a per-tool guess.
    int? realSys, realMcp;
    final m = AgentController.instance.selectedModel;
    if (m != null) {
      try {
        final r = await http
            .get(AgentController.instance.client
                .uri('/experimental/tool', {'provider': m.providerId, 'model': m.id}))
            .timeout(const Duration(seconds: 4));
        if (r.statusCode == 200) {
          var sys = 0, mcp = 0;
          for (final t in (jsonDecode(r.body) as List).whereType<Map>()) {
            final id = '${t['id']}';
            final n = ('${t['description'] ?? ''}'.length + jsonEncode(t['parameters'] ?? const {}).length) ~/ 4 + 12;
            if (isMcp(id)) {
              mcp += n;
            } else {
              sys += n;
            }
          }
          realSys = sys;
          realMcp = mcp;
        }
      } catch (_) {}
    }

    // Skills cost context only through the `skill` tool, whose description
    // lists every installed skill's name + one line, even before one is used.
    var skillsTok = 0;
    final hasSkillTool = toolIds.isEmpty || toolIds.any((t) => t == 'skill' || t.endsWith('_skill'));
    if (hasSkillTool) {
      try {
        final docs = await SkillRepository.list().timeout(const Duration(seconds: 3));
        for (final d in docs) {
          skillsTok += 20 + (d.name.length + d.description.length) ~/ 4;
        }
      } catch (_) {}
    }
    // Agents cost context through the `task` tool, whose description lists
    // every helper agent's name + description.
    var agentsTok = 0;
    final hasTaskTool = toolIds.isEmpty || toolIds.contains('task');
    if (hasTaskTool) {
      for (final a in AgentController.instance.agents) {
        if (a.mode == 'primary') continue;
        agentsTok += 20 + (a.name.length + (a.description ?? '').length) ~/ 4;
      }
    }
    var promptTok = 2000;
    try {
      final f = File(await WorkspaceService.hostPath('/root/.config/opencode/AGENTS.md').timeout(const Duration(seconds: 2)));
      if (await f.exists()) promptTok += (await f.length()) ~/ 4;
      // Mark's own rules are added by Mark Brain on the way to the model.
      final cat = File(await WorkspaceService.hostPath('/root/.mui/brain-catalog.json'));
      if (await cat.exists()) {
        final sizes = (jsonDecode(await cat.readAsString()) as Map)['sizes'];
        if (sizes is Map) promptTok += ((sizes['core'] as num?) ?? 0).toInt() ~/ 4;
      }
    } catch (_) {}
    const meta = 40;
    // Tools the AI read with mark_tools (or the user picked) in this chat.
    var tu = (tokens: 0, names: const <String>[]);
    final sid = widget.sessionId;
    if (sid != null) {
      try {
        tu = chatToolUsage(AgentController.instance.store.messages(sid).expand((e) => e.parts));
      } catch (_) {}
    }
    final mcpTok = realMcp ?? mcpTools * _perMcpTool;
    final sysTok = realSys ?? systemTools * _perSystemTool;
    final fixed = mcpTok + sysTok + promptTok + skillsTok + agentsTok + meta;
    // Before the first reply the model has reported nothing yet: the total is
    // what the next message will carry (all fixed parts, no messages).
    final messages = math.max(0, widget.used - fixed - tu.tokens);
    var limit = widget.limit;
    if (limit <= 0) limit = AgentController.instance.selectedModel?.contextLimit ?? 0;
    if (limit <= 0) limit = await _lookupLimit(widget.modelId ?? AgentController.instance.selectedModel?.id);
    // New chat: nothing sent yet, so the window is empty.
    if (widget.used <= 0) return _Split(0, 0, 0, 0, 0, 0, 0, limit);
    return _Split(messages, mcpTok, sysTok, promptTok, skillsTok, agentsTok, meta, limit,
        tools: tu.tokens, toolNames: tu.names);
  }

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 18),
        child: FutureBuilder<_Split>(
          future: _split,
          builder: (context, snap) {
            final s = snap.data;
            // The model's own count once it replied; before that, the estimate
            // of what the next message carries.
            const estimated = false;
            final used = widget.used;
            final limit = s?.limit ?? widget.limit;
            final pct = limit > 0 ? used / limit * 100 : 0.0;
            final total = s == null ? 1 : math.max(1, s.total);
            String pctText(double v) =>
                v <= 0 ? '0%' : v < 0.1 ? '<0.1%' : '${v.toStringAsFixed(1).replaceAll('.0', '')}%';
            Widget row(String label, int v, Color dot) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: Text(label, style: TextStyle(fontSize: 16, color: fg))),
                    SizedBox(
                      width: 64,
                      child: Text(_k(v),
                          textAlign: TextAlign.end,
                          style: TextStyle(fontSize: 15, color: AppColors.textSecondary)),
                    ),
                    SizedBox(
                      width: 68,
                      child: Text(pctText(v / total * 100),
                          textAlign: TextAlign.end, style: TextStyle(fontSize: 15, color: fg)),
                    ),
                  ]),
                );
            final head = s == null
                ? ''
                : limit > 0
                    ? '${estimated ? '~' : ''}${_k(used)}/${_k(limit)}  (${pctText(pct)})'
                    : '${estimated ? '~' : ''}${_k(used)}';
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Expanded(
                  child: Text('Context window', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: fg)),
                ),
                Text(head, style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
              ]),
              const SizedBox(height: 14),
              // Filled up to how much of the model's window is used; with no
              // known window size, the parts share the bar by their size.
              _SegBar(
                parts: s == null
                    ? const []
                    : [
                        (s.messages, _kMsg),
                        (s.mcp, _kMcp),
                        (s.system, _kSys),
                        (s.prompt, _kPrompt),
                        (s.skills, _kSkills),
                        (s.tools, kToolColor),
                        (s.agents, kAgentColor),
                        (s.meta, _kMeta),
                      ],
                limit: limit > 0 ? math.max(limit, total) : total,
              ),
              const SizedBox(height: 12),
              if (s == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else ...[
                row('Messages', s.messages, _kMsg),
                row('MCP tools', s.mcp, _kMcp),
                row('System tools', s.system, _kSys),
                row('System prompt', s.prompt, _kPrompt),
                row('Skills', s.skills, _kSkills),
                row('Tools', s.tools, kToolColor),
                row('Agents', s.agents, kAgentColor),
                row('Meta context', s.meta, _kMeta),
                const SizedBox(height: 10),
                Divider(color: fg.withValues(alpha: 0.10), height: 1),
                const SizedBox(height: 12),
                Text('Split is an estimate; the total comes from the model.',
                    style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
              ],
            ]);
          },
        ),
      ),
    );
  }
}

const _kMsg = Color(0xFF2F80FF);
const _kMcp = Color(0xFFA259FF);
const _kSys = Color(0xFFFF9F0A);
const _kPrompt = Color(0xFF30D158);
const _kSkills = kSkillColor;
const _kMeta = Color(0xFF64D2FF);

/// One bar, each part in its own colour, the rest of the window empty.
class _SegBar extends StatelessWidget {
  final List<(int, Color)> parts;
  final int limit;
  const _SegBar({required this.parts, required this.limit});

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 10,
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth;
          var x = 0.0;
          final bars = <Widget>[];
          for (final (v, color) in parts) {
            if (v <= 0 || x >= w) continue;
            final pw = math.min(math.max(3.0, w * v / limit), w - x);
            bars.add(Positioned(left: x, top: 0, bottom: 0, width: pw, child: ColoredBox(color: color)));
            x += pw;
          }
          return Stack(children: [
            Positioned.fill(child: ColoredBox(color: fg.withValues(alpha: 0.10))),
            ...bars,
          ]);
        }),
      ),
    );
  }
}
