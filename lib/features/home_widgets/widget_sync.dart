import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../../core/widgets/cat_pet.dart';
import '../../services/native_bridge.dart';
import '../agent/state/agent_controller.dart';
import 'widget_frames.dart';
import 'widget_prefs.dart';

/// Drives the home-screen widgets (any character of the widget studio):
/// - nothing running → the cat sleeps (shows the last chat)
/// - a chat is working → the cat types on its laptop
/// - a chat waits for a permission → the cat waves "!"
/// - a run just finished → the cat dances "All done"
///
/// While working it re-sends every minute; the widget falls back to sleep on
/// its own when those stop (app killed), so it never stays stuck on "working".
class WidgetSync with WidgetsBindingObserver {
  WidgetSync._();
  static final instance = WidgetSync._();

  final _agent = AgentController.instance;
  final _prefs = HomeWidgetPrefs.instance;
  Timer? _debounce;
  Timer? _beat;
  String? _last;
  bool _started = false;
  final Set<String> _wasBusy = {};

  /// Session that finished last, shown as "done" until the user opens the app.
  String? _doneId;
  DateTime? _doneAt;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await _prefs.load();
    WidgetsBinding.instance.addObserver(this);
    _agent.store.addListener(_schedule);
    _prefs.addListener(() => push(force: true));
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Back in the app: the user has seen the result, the cat may rest again.
    if (s == AppLifecycleState.resumed && _doneId != null) {
      Future<void>.delayed(const Duration(seconds: 45), () {
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          _doneId = null;
          _schedule();
        }
      });
    }
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1200), push);
  }

  String get _idleTitle {
    final t = _prefs.design.idleTitle.trim();
    return t.isEmpty ? WidgetDesign.defaultIdleTitle : t;
  }

  String get _idleSub {
    final t = _prefs.design.idleSub.trim();
    return t.isEmpty ? WidgetDesign.defaultIdleSub : t;
  }

  String _clean(String? t) {
    final s = (t ?? '').trim();
    return s.isEmpty || s.startsWith('New session') ? 'Untitled chat' : s;
  }

  String _lastLine(String sid) {
    final entries = _agent.store.messages(sid).where((e) => e.info.isAssistant).toList();
    if (entries.isEmpty) return '';
    final line = entries.last.plainText
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'[#*`>_]'), '').trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    return line.length > 90 ? '${line.substring(0, 90)}…' : line;
  }

  Future<void> push({bool force = false}) async {
    final store = _agent.store;
    final roots = store.rootSessions;
    // Track busy → idle to catch "done".
    for (final s in roots) {
      if (store.isBusy(s.id)) {
        _wasBusy.add(s.id);
      } else if (_wasBusy.remove(s.id)) {
        _doneId = s.id;
        _doneAt = DateTime.now();
      }
    }
    final asking = roots.where((s) => store.permissionsFor(s.id).isNotEmpty).firstOrNull;
    final busy = roots.where((s) => store.isBusy(s.id)).firstOrNull;
    final done = _doneId == null ? null : store.session(_doneId!);

    CatMood mood;
    String title;
    String sub;
    String? sid;
    String? dir;
    if (asking != null) {
      mood = CatMood.ask;
      title = 'Needs you';
      sub = _clean(asking.title);
      sid = asking.id;
      dir = asking.directory;
    } else if (busy != null) {
      mood = CatMood.work;
      final n = roots.where((s) => store.isBusy(s.id)).length;
      title = n > 1 ? 'Working on $n chats' : 'Working…';
      sub = _clean(busy.title);
      sid = busy.id;
      dir = busy.directory;
    } else if (done != null) {
      final err = store.realErrorFor(done.id);
      mood = err != null ? CatMood.ask : CatMood.done;
      title = err != null ? 'Task stopped' : 'All done!';
      final line = _lastLine(done.id);
      sub = err != null ? _clean(done.title) : (line.isEmpty ? _clean(done.title) : line);
      sid = done.id;
      dir = done.directory;
    } else {
      mood = CatMood.sleep;
      final s = roots.firstOrNull;
      title = _idleTitle;
      sub = _idleSub;
      sid = s?.id;
      dir = s?.directory;
    }
    final d = _prefs.design;
    if (!d.details) {
      sub = switch (mood) {
        CatMood.sleep => _idleSub,
        CatMood.work => 'Mark is on it',
        CatMood.ask => 'Open Mark to answer',
        CatMood.done => 'Tap to see the result',
      };
    }

    _beat?.cancel();
    if (mood == CatMood.work || mood == CatMood.ask) {
      _beat = Timer(const Duration(seconds: 60), () => push(force: true));
    }
    final key = '${mood.name}|$title|$sub|$sid|${jsonEncode(d.toJson())}';
    if (!force && key == _last) return;
    _last = key;

    String? frames;
    try {
      frames = await WidgetFrames.ensure(d);
    } catch (_) {}
    await NativeBridge.updateWidget({
      'mood': mood.name,
      'title': title,
      'sub': sub,
      'sessionId': sid,
      'directory': (dir == null || dir.isEmpty) ? null : dir,
      'bg': d.bgPreset?.name ?? 'custom',
      // Colours as ARGB ints: the widget draws its rounded background itself,
      // so any colour from the wheel reaches the home screen.
      'bgA': d.bgA,
      'bgB': d.bgB,
      'bgClear': d.bgClear,
      'fg': d.textColor.toARGB32(),
      'label': d.label.trim().isEmpty ? WidgetDesign.defaultLabel : d.label.trim(),
      'idleTitle': _idleTitle,
      'idleSub': _idleSub,
      'pet': d.pet.name,
      'font': d.font.name,
      'frames': frames,
      'interval': WidgetFrames.intervalMs(mood),
      'doneAt': _doneAt?.millisecondsSinceEpoch,
    });
  }
}
