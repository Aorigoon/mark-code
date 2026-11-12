import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/back_icon.dart';
import '../../core/widgets/mui_background.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/simple_sheet.dart';
import '../schedule/background_permissions.dart';
import '../agent/state/agent_controller.dart';
import 'automation_agent_chat.dart';
import 'automation_editors.dart';
import 'automation_engine.dart';
import 'automation_history.dart';
import 'automation_store.dart';
import 'automations_screen.dart' show showAutomationNameSheet;

const double kTileW = 132;
const double kTileH = 118;
const Size kWorld = Size(2400, 1800);

/// The automation as a graph on a dotted canvas (like Make / n8n): the
/// trigger tile, agent tiles and dashed links. Pinch to zoom, drag the
/// background to pan, drag a tile to move it, tap a tile for its menu, the
/// "+" on a tile adds the next agent after it. Changes save by themselves.
class AutomationCanvasScreen extends StatefulWidget {
  final String automationId;
  const AutomationCanvasScreen({super.key, required this.automationId});

  @override
  State<AutomationCanvasScreen> createState() => _AutomationCanvasScreenState();
}

class _AutomationCanvasScreenState extends State<AutomationCanvasScreen> with SingleTickerProviderStateMixin {
  final _store = AutomationStore.instance;
  final _view = TransformationController();
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  Animation<Matrix4>? _tween;
  final List<Automation> _undo = [];
  final List<Automation> _redo = [];
  Automation? _a;
  Timer? _saveDebounce;
  Timer? _poll;

  /// The top button reads Create the first time (nothing built yet) and
  /// Change once something was edited here.
  late bool _wasEmpty;
  bool _dirty = false;

  Future<void> _done() async {
    await _saveNow();
    if (mounted) Navigator.maybePop(context);
  }

  /// Set while the user picks the target of a new link.
  String? _linkFrom;

  @override
  void initState() {
    super.initState();
    _wasEmpty = _store.byId(widget.automationId)?.isEmpty ?? true;
    _anim.addListener(() {
      final t = _tween;
      if (t != null) _view.value = t.value;
    });
    _a = _store.byId(widget.automationId);
    _store.addListener(_fromStore);
    AutomationEngine.live.addListener(_changed);
    _store.reload();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _store.reload());
    WidgetsBinding.instance.addPostFrameCallback((_) => _fit(animate: false));
  }

  @override
  void dispose() {
    _anim.dispose();
    _store.removeListener(_fromStore);
    AutomationEngine.live.removeListener(_changed);
    _poll?.cancel();
    if (_saveDebounce?.isActive ?? false) {
      _saveDebounce!.cancel();
      if (_a != null) _store.upsert(_a!);
    }
    _view.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _fromStore() {
    // Keep local edits that are not saved yet; pick up session ids etc.
    if (_saveDebounce?.isActive ?? false) return;
    final s = _store.byId(widget.automationId);
    if (s != null && mounted) setState(() => _a = s);
  }

  void _edit(Automation next, {bool undoable = true, bool now = false}) {
    _dirty = true;
    final cur = _a;
    if (cur == null) return;
    if (undoable) {
      _undo.add(cur);
      _redo.clear();
      if (_undo.length > 40) _undo.removeAt(0);
    }
    setState(() => _a = next);
    _saveDebounce?.cancel();
    if (now) {
      _store.upsert(next);
    } else {
      _saveDebounce = Timer(const Duration(milliseconds: 600), () => _store.upsert(_a!));
    }
  }

  Future<void> _saveNow() async {
    _saveDebounce?.cancel();
    if (_a != null) await _store.upsert(_a!);
  }

  void _toast(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------ view

  Rect _bounds(Automation a) {
    var r = Rect.fromLTWH(a.triggerX, a.triggerY, kTileW, kTileH);
    for (final n in a.nodes) {
      r = r.expandToInclude(Rect.fromLTWH(n.x, n.y, kTileW, kTileH));
    }
    return r.inflate(40);
  }

  void _fit({bool animate = true}) {
    final a = _a;
    if (a == null || !mounted) return;
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final avail = Size(size.width - 76, size.height - pad.top - pad.bottom - 190);
    final b = _bounds(a);
    final scale = math.min(1.15, math.min(avail.width / b.width, avail.height / b.height)).clamp(0.3, 1.15);
    final dx = 64 + (avail.width - b.width * scale) / 2 - b.left * scale;
    final dy = pad.top + 112 + (avail.height - b.height * scale) / 2 - b.top * scale;
    final target = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    if (!animate) {
      _view.value = target;
      return;
    }
    _tween = Matrix4Tween(begin: _view.value.clone(), end: target)
        .animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _anim.forward(from: 0);
  }

  /// A free spot right of [from] (or of the trigger).
  Offset _spotAfter(Automation a, String from) {
    final src = from == kTriggerId ? Offset(a.triggerX, a.triggerY) : Offset(a.node(from)!.x, a.node(from)!.y);
    var p = src + const Offset(kTileW + 70, 0);
    bool taken(Offset o) => a.nodes.any((n) => (Offset(n.x, n.y) - o).distance < 90);
    var tries = 0;
    while (taken(p) && tries++ < 12) {
      p += const Offset(0, kTileH + 40);
    }
    return Offset(p.dx.clamp(0, kWorld.width - kTileW), p.dy.clamp(0, kWorld.height - kTileH));
  }

  // ------------------------------------------------------------ actions

  /// Rail "Manager": one agent that collects every other agent's result and
  /// delivers the final answer. A second tap opens its settings.
  Future<void> _addManager() async {
    final a = _a;
    if (a == null) return;
    final have = a.nodes.where((n) => n.isManager).firstOrNull;
    if (have != null) {
      final edited = await Navigator.push<AutoNode>(
          context, MaterialPageRoute(builder: (_) => AgentEditorScreen(node: have, automation: a)));
      if (edited != null && mounted) {
        _edit((_a ?? a).withNode(edited), now: true);
        await _store.upsert((_a ?? a).withNode(edited));
      }
      return;
    }
    final b = _bounds(a);
    final node = AutoNode(
      id: Automation.newNodeId(),
      name: 'Manager',
      instruction: 'Collect every agent\'s result, check it, fix gaps, and give me one short final answer with '
          'the important links.',
      look: 'bot',
      x: (b.right + 60).clamp(0, kWorld.width - kTileW).toDouble(),
      y: (b.center.dy - kTileH / 2).clamp(0, kWorld.height - kTileH).toDouble(),
      role: 'manager',
      deliver: const {'notify'},
    );
    HapticFeedback.selectionClick();
    final next = a.withNode(node);
    _saveDebounce?.cancel();
    _edit(next, now: true);
    await _store.upsert(next);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
  }

  Future<void> _addAgent({String? after}) async {
    final a = _a;
    if (a == null) return;
    final from = after ?? (a.nodes.isEmpty ? kTriggerId : a.nodes.last.id);
    final spot = _spotAfter(a, from);
    // No form: the agent opens as a chat and its first message is its job.
    final node = AutoNode(
      id: Automation.newNodeId(),
      name: 'New agent',
      instruction: '',
      x: spot.dx,
      y: spot.dy,
      setupPending: true,
    );
    HapticFeedback.selectionClick();
    final next = a.withNode(node).link(from, node.id);
    _saveDebounce?.cancel();
    _edit(next, now: true);
    await _store.upsert(next);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AutomationAgentChatScreen(automationId: a.id, nodeId: node.id)),
    );
  }

  Future<void> _editTrigger({AutoTrigger? start}) async {
    final a = _a;
    if (a == null) return;
    final r = await Navigator.push<TriggerResult>(
      context,
      MaterialPageRoute(builder: (_) => TriggerEditorScreen(trigger: start ?? a.trigger, selfId: a.id)),
    );
    if (r == null || !mounted) return;
    _edit(a.copyWith(trigger: r.trigger), now: true);
    if (r.runNow) {
      await _runOnce();
    } else if (r.trigger.kind != AutoTriggerKind.manual && mounted) {
      await showBackgroundPermissionsSheet(context, onlyOnce: true);
    }
  }

  Future<void> _nodeMenu(AutoNode n) async {
    final a = _a;
    if (a == null) return;
    final hasOut = a.edges.any((e) => e.from == n.id);
    final hasIn = a.edges.any((e) => e.to == n.id);
    final pick = await showSimpleSheet(
      context,
      title: n.name,
      rows: [
        'Open chat',
        'Edit agent',
        'Add agent after',
        'Connect to…',
        if (hasIn || hasOut) 'Remove links',
        'Delete agent',
      ],
      danger: {'Delete agent'},
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'Open chat':
        await Navigator.push(context,
            MaterialPageRoute(builder: (_) => AutomationAgentChatScreen(automationId: a.id, nodeId: n.id)));
      case 'Edit agent':
        final edited = await Navigator.push<AutoNode>(
            context, MaterialPageRoute(builder: (_) => AgentEditorScreen(node: n, automation: a)));
        if (edited != null && mounted) {
          _edit((_a ?? a).withNode(edited), now: true);
          await _store.upsert((_a ?? a).withNode(edited));
          if (edited.setupPending && mounted) {
            await Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => AutomationAgentChatScreen(automationId: a.id, nodeId: n.id, sendSetup: true)));
          }
        }
      case 'Add agent after':
        await _addAgent(after: n.id);
      case 'Connect to…':
        setState(() => _linkFrom = n.id);
      case 'Remove links':
        _edit(a.copyWith(edges: a.edges.where((e) => e.from != n.id && e.to != n.id).toList()));
      case 'Delete agent':
        _edit(a.withoutNode(n.id), now: true);
    }
  }

  void _tapTile(String id) {
    final from = _linkFrom;
    final a = _a;
    if (from != null && a != null) {
      setState(() => _linkFrom = null);
      if (id == kTriggerId || id == from) return;
      final next = a.link(from, id);
      if (identical(next, a)) {
        _toast('That link would make a loop.');
      } else {
        HapticFeedback.selectionClick();
        _edit(next);
      }
      return;
    }
    if (id == kTriggerId) {
      _editTrigger();
    } else {
      final n = a?.node(id);
      if (n != null) _nodeMenu(n);
    }
  }

  void _move(String id, Offset delta) {
    final a = _a;
    if (a == null) return;
    double cx(double v) => v.clamp(0, kWorld.width - kTileW);
    double cy(double v) => v.clamp(0, kWorld.height - kTileH);
    if (id == kTriggerId) {
      _edit(a.copyWith(triggerX: cx(a.triggerX + delta.dx), triggerY: cy(a.triggerY + delta.dy)), undoable: false);
    } else {
      final n = a.node(id)!;
      _edit(a.withNode(n.copyWith(x: cx(n.x + delta.dx), y: cy(n.y + delta.dy))), undoable: false);
    }
  }

  /// Lays the graph out in columns by depth.
  void _tidy() {
    final a = _a;
    if (a == null) return;
    final depth = <String, int>{for (final n in a.nodes) n.id: 0};
    for (var pass = 0; pass < a.nodes.length; pass++) {
      for (final e in a.edges) {
        if (e.from == kTriggerId || !depth.containsKey(e.from) || !depth.containsKey(e.to)) continue;
        depth[e.to] = math.max(depth[e.to]!, depth[e.from]! + 1);
      }
    }
    final count = <int, int>{};
    for (final d in depth.values) {
      count[d] = (count[d] ?? 0) + 1;
    }
    final rows = <int, int>{};
    const gapY = kTileH + 44.0;
    final nodes = <AutoNode>[];
    for (final n in a.nodes) {
      final d = depth[n.id]!;
      final i = rows[d] = (rows[d] ?? -1) + 1;
      final y = a.triggerY + (i - (count[d]! - 1) / 2) * gapY;
      nodes.add(n.copyWith(
        x: (a.triggerX + (d + 1) * (kTileW + 64)).clamp(0, kWorld.width - kTileW),
        y: y.clamp(0, kWorld.height - kTileH),
      ));
    }
    HapticFeedback.selectionClick();
    _edit(a.copyWith(nodes: nodes), now: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
  }

  Future<void> _runOnce() async {
    final a = _a;
    if (a == null) return;
    if (a.nodes.isEmpty) {
      _toast('Add an agent first.');
      return;
    }
    if (AutomationLiveRun.isRunning(a.id)) return;
    await _saveNow();
    HapticFeedback.selectionClick();
    final r = await AutomationLiveRun.run(a.id);
    if (!mounted || r == null) return;
    final failed = r.nodes.values.where((n) => n.status != 'done').length;
    _toast(failed == 0 ? 'All ${r.nodes.length} agents finished.' : '$failed agent${failed == 1 ? '' : 's'} did not finish.');
  }

  Future<void> _rename() async {
    final a = _a;
    if (a == null) return;
    final name = await showAutomationNameSheet(context, initial: a.title);
    if (name != null && name.isNotEmpty && mounted) _edit(a.copyWith(title: name), now: true);
  }

  Future<void> _menu() async {
    final a = _a;
    if (a == null) return;
    final pick = await showSimpleSheet(
      context,
      title: a.title,
      rows: ['Rename', a.enabled ? 'Pause' : 'Resume', 'Run history', 'Delete automation'],
      danger: {'Delete automation'},
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'Rename':
        await _rename();
      case 'Pause':
        _edit(a.copyWith(enabled: false), now: true);
      case 'Resume':
        _edit(a.copyWith(enabled: true), now: true);
      case 'Run history':
        _history();
      case 'Delete automation':
        final sure = await showSimpleSheet(context, title: 'Delete "${a.title}"?', rows: ['Delete'], danger: {'Delete'});
        if (sure != 'Delete' || !mounted) return;
        _saveDebounce?.cancel();
        await _store.delete(a.id);
        if (mounted) Navigator.pop(context);
    }
  }

  void _history() => Navigator.push(
      context, MaterialPageRoute(builder: (_) => AutomationHistoryScreen(automationId: widget.automationId)));

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final top = MediaQuery.paddingOf(context).top;
    if (a == null) {
      return MuiPage(
        title: 'Automation',
        empty: Center(
          child: Text(_store.loaded ? 'This automation was deleted.' : '',
              style: TextStyle(fontSize: 16, color: AppColors.textTertiary)),
        ),
      );
    }
    final live = AutomationEngine.live.value[a.id];
    final run = live ?? _store.lastRun(a.id);
    final running = run?.status == 'running' && run!.effectiveStatus == 'running';
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MuiBackground(
        child: Stack(children: [
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _view,
              constrained: false,
              minScale: 0.3,
              maxScale: 2.2,
              // No clamping: a small graph stays centred at any zoom.
              boundaryMargin: const EdgeInsets.all(double.infinity),
              child: SizedBox.fromSize(
                size: kWorld,
                child: AutomationGraph(
                  automation: a,
                  run: run,
                  linking: _linkFrom != null,
                  onTap: _tapTile,
                  onMove: _move,
                  onPlus: (id) => _addAgent(after: id),
                ),
              ),
            ),
          ),
          // Top bar: back, name, Run once, search-like menu.
          Positioned(
            left: 12,
            right: 12,
            top: top + 8,
            child: Row(children: [
              GlassCircleButton(
                tooltip: 'Back',
                onTap: () => Navigator.maybePop(context),
                child: MarkBackIcon(size: 23, color: AppColors.textPrimary),
              ),
              const Spacer(),
              _RunPill(running: running, onTap: running ? null : _runOnce),
              const SizedBox(width: 8),
              GlassCircleButton(
                tooltip: 'More',
                onTap: _menu,
                child: Icon(Icons.more_horiz_rounded, size: 22, color: AppColors.textPrimary),
              ),
            ]),
          ),
          // Left tool rail.
          Positioned(
            left: 12,
            top: top + 62,
            child: _ToolRail(children: [
              _RailButton(icon: Icons.bolt_rounded, tip: 'Trigger', onTap: _editTrigger),
              _RailButton(icon: Icons.account_tree_outlined, tip: 'Tidy up', onTap: _tidy),
              _RailButton(icon: Icons.fit_screen_rounded, tip: 'Fit', onTap: _fit),
              _RailButton(icon: Icons.workspace_premium_outlined, tip: 'Manager agent', onTap: _addManager),
            ]),
          ),
          if (_linkFrom != null)
            Positioned(
              left: 70,
              right: 16,
              top: top + 62,
              child: _Banner(
                text: 'Tap the agent to connect to',
                onCancel: () => setState(() => _linkFrom = null),
              ),
            ),
          if (a.nodes.isEmpty)
            Positioned(
              left: 32,
              right: 32,
              bottom: 120,
              child: Text(
                'Tap + to add your first agent. Its chat opens: tell it its job there and it sets itself up.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14.5, height: 1.4, color: AppColors.textTertiary),
              ),
            ),
          // Bottom: + with undo and redo on the left, Create on the right.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Row(children: [
                FrostedBox(
                  radius: 25,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      // The + fills the pill's left end: its circle is the corner.
                      _CenterButton(onTap: () => _addAgent()),
                      _BarButton(
                        icon: Icons.undo_rounded,
                        tip: 'Undo',
                        slim: true,
                        onTap: _undo.isEmpty
                            ? null
                            : () {
                                _redo.add(_a!);
                                _edit(_undo.removeLast(), undoable: false);
                              },
                      ),
                      _BarButton(
                        icon: Icons.redo_rounded,
                        tip: 'Redo',
                        slim: true,
                        onTap: _redo.isEmpty
                            ? null
                            : () {
                                _undo.add(_a!);
                                _edit(_redo.removeLast(), undoable: false);
                              },
                      ),
                      const SizedBox(width: 6),
                    ]),
                  ),
                ),
                const Spacer(),
                _CreateButton(label: _wasEmpty ? 'Create' : (_dirty ? 'Change' : 'Done'), onTap: _done),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------ graph

/// The world: dotted grid, links and tiles. Public for screenshot tests.
class AutomationGraph extends StatelessWidget {
  final Automation automation;
  final AutoRun? run;
  final bool linking;
  final ValueChanged<String> onTap;
  final void Function(String id, Offset delta) onMove;
  final ValueChanged<String> onPlus;

  const AutomationGraph({
    super.key,
    required this.automation,
    this.run,
    this.linking = false,
    required this.onTap,
    required this.onMove,
    required this.onPlus,
  });

  @override
  Widget build(BuildContext context) {
    final a = automation;
    Widget tile(String id, double x, double y, Widget child) => Positioned(
          left: x,
          top: y,
          width: kTileW + 18,
          height: kTileH,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap(id),
            onPanUpdate: (d) => onMove(id, d.delta),
            child: Stack(clipBehavior: Clip.none, children: [
              SizedBox(width: kTileW, height: kTileH, child: child),
              Positioned(
                left: kTileW - 4,
                top: kTileH / 2 - 11,
                child: GestureDetector(onTap: () => onPlus(id), child: const _PlusDot()),
              ),
            ]),
          ),
        );
    return Stack(children: [
      Positioned.fill(child: CustomPaint(painter: _GridPainter(AppColors.ink.withValues(alpha: AppColors.light ? 0.10 : 0.09)))),
      Positioned.fill(
        child: CustomPaint(painter: _LinksPainter(a, run, AppColors.ink.withValues(alpha: AppColors.light ? 0.35 : 0.32))),
      ),
      tile(
        kTriggerId,
        a.triggerX,
        a.triggerY,
        _Tile(
          icon: Icons.bolt_rounded,
          tint: const Color(0xFFF9A8D4),
          title: 'Trigger',
          subtitle: a.trigger.label,
          status: null,
          dim: linking,
        ),
      ),
      for (final n in a.nodes)
        tile(
          n.id,
          n.x,
          n.y,
          _Tile(
            icon: n.isManager ? Icons.workspace_premium_rounded : AgentLook.of(n.look).icon,
            tint: Color(n.colorValue),
            title: n.name.isEmpty ? 'Agent' : n.name,
            subtitle: _modelLabel(n),
            badge: n.isManager ? 'Manager' : null,
            status: run?.nodes[n.id]?.status,
            setup: n.setupPending,
            highlight: linking,
          ),
        ),
    ]);
  }
}

/// The model an agent runs on, short ("Flash Free", "Same as chat").
String _modelLabel(AutoNode n) {
  final ref = n.model;
  if (ref == null) return 'Chat model';
  final m = AgentController.instance.providers.findRef(ref);
  return m?.name ?? ref.split('/').last;
}

class _Tile extends StatelessWidget {
  final String? badge;
  final IconData icon;
  final Color tint;
  final String title;
  final String subtitle;
  final String? status;
  final bool setup;
  final bool dim;
  final bool highlight;
  const _Tile({
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.status,
    this.setup = false,
    this.dim = false,
    this.highlight = false,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    final bg = Color.alphaBlend(tint.withValues(alpha: light ? 0.28 : 0.16), AppColors.surface);
    final ring = switch (status) {
      'running' => AppColors.ink.withValues(alpha: 0.85),
      'done' => AppColors.success,
      'error' || 'timeout' => AppColors.danger,
      'skipped' => AppColors.textTertiary,
      _ => highlight ? AppColors.ink.withValues(alpha: 0.6) : AppColors.ink.withValues(alpha: light ? 0.08 : 0.07),
    };
    final iconColor = light ? Color.lerp(tint, Colors.black, 0.5)! : tint;
    final tile = AnimatedOpacity(
      opacity: dim ? 0.45 : 1,
      duration: const Duration(milliseconds: 150),
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: ring, width: status == null && !highlight ? 1 : 1.8),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: light ? 0.06 : 0.25), blurRadius: 14, offset: const Offset(0, 4))],
        ),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.surface.withValues(alpha: light ? 0.9 : 0.55)),
              child: Icon(icon, size: 22, color: iconColor),
            ),
            if (status == 'running')
              const Positioned(
                right: -4,
                top: -4,
                child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6)),
              )
            else if (status == 'done' || status == 'error' || status == 'timeout' || setup)
              Positioned(
                right: -3,
                top: -3,
                child: Container(
                  width: 15,
                  height: 15,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: status == 'done'
                        ? AppColors.success
                        : (status == null ? AppColors.warning : AppColors.danger),
                  ),
                  child: Icon(
                    status == 'done' ? Icons.check_rounded : (status == null ? Icons.priority_high_rounded : Icons.close_rounded),
                    size: 11,
                    color: Colors.black,
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 7),
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 2),
          Text(subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        ]),
      ),
    );
    if (badge == null) return tile;
    // The Manager badge sits on the tile's top edge.
    return Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(child: tile),
      Positioned(
        top: -9,
        left: 0,
        right: 0,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(9)),
            child: Text(badge!, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.black)),
          ),
        ),
      ),
    ]);
  }
}

class _PlusDot extends StatelessWidget {
  const _PlusDot();
  @override
  Widget build(BuildContext context) => Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.surface,
          border: Border.all(color: AppColors.ink.withValues(alpha: 0.18)),
        ),
        child: Icon(Icons.add_rounded, size: 15, color: AppColors.textSecondary),
      );
}

class _GridPainter extends CustomPainter {
  final Color color;
  _GridPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    const step = 24.0;
    for (var x = step; x < size.width; x += step) {
      for (var y = step; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1.1, p);
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.color != color;
}

/// Dashed curves from each tile's right side to the next tile's left side,
/// with an arrow; a running/finished link is drawn solid.
class _LinksPainter extends CustomPainter {
  final Automation a;
  final AutoRun? run;
  final Color color;
  _LinksPainter(this.a, this.run, this.color);

  Rect _rect(String id) {
    if (id == kTriggerId) return Rect.fromLTWH(a.triggerX, a.triggerY, kTileW, kTileH);
    final n = a.node(id);
    return n == null ? Rect.zero : Rect.fromLTWH(n.x, n.y, kTileW, kTileH);
  }

  @override
  void paint(Canvas canvas, Size size) {
    // A Manager collects every agent: leaves without a link to it still
    // draw one, so the flow reads end to end.
    final links = [...a.edges];
    for (final m in a.nodes.where((n) => n.isManager)) {
      for (final n in a.nodes) {
        if (n.isManager || a.edges.any((e) => e.from == n.id)) continue;
        links.add(AutoEdge(n.id, m.id));
      }
    }
    for (final e in links) {
      final s = _rect(e.from), t = _rect(e.to);
      if (s == Rect.zero || t == Rect.zero) continue;
      Offset p0, p3, c1, c2;
      final horizontal = (t.center.dx - s.center.dx).abs() >= (t.center.dy - s.center.dy).abs() * 0.8;
      if (horizontal) {
        final right = t.center.dx >= s.center.dx;
        p0 = right ? s.centerRight + const Offset(18, 0) : s.centerLeft;
        p3 = right ? t.centerLeft : t.centerRight;
        final k = (p3.dx - p0.dx).abs() * 0.45 + 20;
        c1 = p0 + Offset(right ? k : -k, 0);
        c2 = p3 + Offset(right ? -k : k, 0);
      } else {
        final down = t.center.dy >= s.center.dy;
        p0 = down ? s.bottomCenter : s.topCenter;
        p3 = down ? t.topCenter : t.bottomCenter;
        final k = (p3.dy - p0.dy).abs() * 0.45 + 20;
        c1 = p0 + Offset(0, down ? k : -k);
        c2 = p3 + Offset(0, down ? -k : k);
      }
      final path = Path()
        ..moveTo(p0.dx, p0.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p3.dx, p3.dy);
      final st = run?.nodes[e.to]?.status;
      final active = st == 'running' || st == 'done';
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = active ? 2 : 1.6
        ..strokeCap = StrokeCap.round
        ..color = st == 'done' ? AppColors.success.withValues(alpha: 0.8) : color;
      if (active) {
        canvas.drawPath(path, paint);
      } else {
        for (final m in path.computeMetrics()) {
          var d = 0.0;
          while (d < m.length) {
            canvas.drawPath(m.extractPath(d, math.min(d + 6, m.length)), paint);
            d += 11;
          }
        }
      }
      // Arrow head at the target, plus a dot at the source.
      final dir = (p3 - c2);
      final ang = math.atan2(dir.dy, dir.dx);
      final head = Path()
        ..moveTo(p3.dx, p3.dy)
        ..lineTo(p3.dx - 9 * math.cos(ang - 0.45), p3.dy - 9 * math.sin(ang - 0.45))
        ..lineTo(p3.dx - 9 * math.cos(ang + 0.45), p3.dy - 9 * math.sin(ang + 0.45))
        ..close();
      canvas.drawPath(head, Paint()..color = paint.color);
      canvas.drawCircle(p0, 3, Paint()..color = paint.color);
    }
  }

  @override
  bool shouldRepaint(_LinksPainter old) => true;
}

// ------------------------------------------------------------ chrome

class _RunPill extends StatelessWidget {
  final bool running;
  final VoidCallback? onTap;
  const _RunPill({required this.running, this.onTap});

  @override
  Widget build(BuildContext context) => FrostedBox(
        radius: 21,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: SizedBox(
              height: 42,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 14, 0),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.accent),
                    child: running
                        ? Padding(
                            padding: const EdgeInsets.all(8),
                            child: CircularProgressIndicator(strokeWidth: 1.6, color: AppColors.onAccent),
                          )
                        : Icon(Icons.play_arrow_rounded, size: 20, color: AppColors.onAccent),
                  ),
                  const SizedBox(width: 8),
                  Text(running ? 'Running' : 'Run once',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                ]),
              ),
            ),
          ),
        ),
      );
}

class _ToolRail extends StatelessWidget {
  final List<Widget> children;
  const _ToolRail({required this.children});

  @override
  Widget build(BuildContext context) => FrostedBox(
        radius: 24,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
          child: Material(type: MaterialType.transparency, child: Column(mainAxisSize: MainAxisSize.min, children: children)),
        ),
      );
}

class _RailButton extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  const _RailButton({required this.icon, required this.tip, required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 42, height: 42, child: Icon(icon, size: 22, color: AppColors.textPrimary)),
        ),
      );
}

class _BarButton extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;
  final bool slim;
  const _BarButton({required this.icon, required this.tip, this.onTap, this.slim = false});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: slim ? 44 : 50,
            height: slim ? 50 : 46,
            child: Icon(icon, size: slim ? 20 : 22, color: onTap == null ? AppColors.textTertiary : AppColors.textPrimary),
          ),
        ),
      );
}

class _CenterButton extends StatelessWidget {
  final VoidCallback onTap;
  const _CenterButton({required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.accent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 50, height: 50, child: Icon(Icons.add_rounded, size: 27, color: AppColors.onAccent)),
        ),
      );
}

/// Solid pill as tall as the + pill (50), bottom right of the canvas.
class _CreateButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _CreateButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.accent,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 50,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 26),
              child: Center(
                widthFactor: 1,
                child: Text(label,
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: AppColors.onAccent)),
              ),
            ),
          ),
        ),
      );
}

class _Banner extends StatelessWidget {
  final String text;
  final VoidCallback onCancel;
  const _Banner({required this.text, required this.onCancel});

  @override
  Widget build(BuildContext context) => FrostedBox(
        radius: 22,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: Row(children: [
            Icon(Icons.link_rounded, size: 19, color: AppColors.textSecondary),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(fontSize: 14, color: AppColors.textPrimary))),
            TextButton(onPressed: onCancel, child: const Text('Cancel')),
          ]),
        ),
      );
}

