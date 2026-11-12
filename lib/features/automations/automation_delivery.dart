import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'automation_store.dart';

/// Where a finished run goes: a phone notification and/or the webhook's
/// reply topic, for each final agent that asks for it; then the automations
/// that follow this one.
class AutomationDelivery {
  AutomationDelivery._();

  /// Sends one notification (UI isolate: NativeBridge, background: the
  /// schedule channel). Set by whoever runs the automation.
  static Future<void> Function(String title, String text, String? sessionId, String? directory)? notifier;

  /// Replaces the HTTP client in tests.
  static http.Client Function()? debugClient;

  /// The automation's final answer: the last final agent that finished.
  static String finalAnswer(Automation a, AutoRun run) {
    for (final n in a.finalNodes.reversed) {
      final r = run.nodes[n.id];
      final text = (r?.reply ?? r?.summary ?? '').trim();
      if (r?.status == 'done' && text.isNotEmpty) return text;
    }
    return '';
  }

  /// Delivers the run. Returns the ids of enabled automations whose trigger
  /// follows this one; the caller runs them with [finalAnswer] as input.
  static Future<List<String>> deliver(Automation a, AutoRun run, {Iterable<Automation>? all}) async {
    final answer = finalAnswer(a, run);
    for (final n in a.finalNodes) {
      final r = run.nodes[n.id];
      if (r?.status != 'done') continue;
      final text = (r?.reply ?? r?.summary ?? '').trim();
      if (text.isEmpty) continue;
      if (n.deliver.contains('notify') && notifier != null) {
        final short = text.length > 400 ? '${text.substring(0, 400)}…' : text;
        try {
          await notifier!('${a.title} · ${n.name}', short, r?.sessionId, a.projectDir);
        } catch (_) {}
      }
      if (n.deliver.contains('webhook') && a.trigger.webhookReplyUrl != null) {
        await reply(a, text);
      }
    }
    if (answer.isEmpty) return const [];
    return [
      for (final o in all ?? AutomationStore.instance.items)
        if (o.enabled && o.id != a.id && o.trigger.kind == AutoTriggerKind.after && o.trigger.source == a.id) o.id,
    ];
  }

  /// Posts [text] to the webhook's reply topic.
  static Future<bool> reply(Automation a, String text) async {
    final url = a.trigger.webhookReplyUrl;
    if (url == null) return false;
    final c = debugClient?.call() ?? http.Client();
    try {
      final r = await c.post(Uri.parse(url), body: utf8.encode(text), headers: {'Title': a.title});
      return r.statusCode >= 200 && r.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      c.close();
    }
  }
}

/// Webhook triggers: reads new messages posted to the automation's topic
/// on the public relay (ntfy.sh poll API, no account needed).
class AutomationWebhooks {
  AutomationWebhooks._();

  static String _key(String id) => 'mui.auto.hook.$id';

  /// New messages since the last check, oldest first. The very first check
  /// only marks the start, so old messages never run.
  static Future<List<String>> poll(Automation a) async {
    final url = a.trigger.webhookUrl;
    if (url == null) return const [];
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final since = p.getString(_key(a.id));
    if (since == null) {
      await p.setString(_key(a.id), '${DateTime.now().millisecondsSinceEpoch ~/ 1000}');
      return const [];
    }
    final c = AutomationDelivery.debugClient?.call() ?? http.Client();
    try {
      final r = await c.get(Uri.parse('$url/json?poll=1&since=$since')).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return const [];
      final out = <String>[];
      String? last;
      for (final line in const LineSplitter().convert(utf8.decode(r.bodyBytes))) {
        if (line.trim().isEmpty) continue;
        try {
          final j = jsonDecode(line) as Map<String, Object?>;
          if (j['event'] != 'message') continue;
          last = '${j['id']}';
          final title = '${j['title'] ?? ''}'.trim();
          final msg = '${j['message'] ?? ''}'.trim();
          if (msg.isNotEmpty) out.add(title.isEmpty ? msg : '$title\n$msg');
        } catch (_) {}
      }
      if (last != null) await p.setString(_key(a.id), last);
      return out;
    } catch (_) {
      return const [];
    } finally {
      c.close();
    }
  }

  /// Forgets the read position (a new link was made).
  static Future<void> reset(String id) async => (await SharedPreferences.getInstance()).remove(_key(id));

  static Timer? _timer;
  static bool _busy = false;

  /// While Mark is open: check every webhook automation every few seconds
  /// and run it for each new message ([runOne] does the run).
  static void start(Future<void> Function(String id, String input) runOne) {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) async {
      if (_busy) return;
      _busy = true;
      try {
        for (final a in AutomationStore.instance.items) {
          if (!a.enabled || a.trigger.kind != AutoTriggerKind.webhook) continue;
          for (final m in await poll(a)) {
            await runOne(a.id, m);
          }
        }
      } catch (_) {
      } finally {
        _busy = false;
      }
    });
  }
}
