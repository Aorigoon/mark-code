import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../state/agent_controller.dart';
import '../state/run_watchdog.dart';
import 'step_ui.dart' show formatDuration;

/// Shown inside the running reply when the watchdog thinks it is slow or
/// stuck: what is running, for how long nothing came out, the process list
/// on demand, and Stop / Wait. After an automatic stop it says so.
class StallBanner extends StatefulWidget {
  final String sessionId;
  const StallBanner({super.key, required this.sessionId});

  @override
  State<StallBanner> createState() => _StallBannerState();
}

class _StallBannerState extends State<StallBanner> {
  @override
  Widget build(BuildContext context) {
    final dog = AgentController.instance.watchdog;
    return ListenableBuilder(
      listenable: dog,
      builder: (context, _) {
        final info = dog.infoFor(widget.sessionId);
        if (info == null || info.level == StallLevel.none) return const SizedBox.shrink();
        return _line(info);
      },
    );
  }

  /// One quiet line, no card and no buttons: how long nothing came out and
  /// when Mark stops it, or that it was stopped.
  Widget _line(StallInfo info) {
    final stopped = info.level == StallLevel.stuck;
    final quiet = formatDuration(info.quiet);
    final what = info.isCommand
        ? 'Command se output nahi aaya'
        : 'Model se jawab nahi aaya';
    final text = stopped
        ? '$quiet khamoshi ke baad roka gaya — wajah poochhi ja rahi hai'
        : '$what ($quiet) · ${formatDuration(info.stopsIn)} me rok dunga';
    final color = stopped ? AppColors.danger : AppColors.textTertiary;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Row(
        children: [
          Icon(stopped ? Icons.block_rounded : Icons.hourglass_bottom_rounded, size: 14, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: color, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ],
      ),
    );
  }
}

/// A `[Mark watchdog]` message the app sent for the user: a small system
/// line instead of a user bubble, expandable to the full note.
class WatchdogNoteLine extends StatefulWidget {
  final String text;
  const WatchdogNoteLine({super.key, required this.text});

  /// The watchdog's notes and Mark's own "[Mark] ..." follow-ups (a secret
  /// saved after the AI stopped waiting).
  static bool matches(String text) {
    final t = text.trimLeft();
    return t.startsWith(RunWatchdog.watchdogTag) || t.startsWith('[Mark] ');
  }

  @override
  State<WatchdogNoteLine> createState() => _WatchdogNoteLineState();
}

class _WatchdogNoteLineState extends State<WatchdogNoteLine> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final cmd = RegExp(r'^Command: (.+)$', multiLine: true).firstMatch(widget.text)?.group(1);
    final t = widget.text.trimLeft();
    if (t.startsWith('[Mark] ')) {
      final first = t.substring(7).split(RegExp(r'(?<=\.)\s')).first;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(Icons.check_circle_outline_rounded, size: 15, color: AppColors.textTertiary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                first,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: AppColors.textTertiary),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _open = !_open),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.shield_outlined, size: 15, color: AppColors.textTertiary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    cmd == null
                        ? 'Mark stopped a silent run and asked the AI to explain'
                        : 'Mark stopped "$cmd" and asked the AI to explain',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, color: AppColors.textTertiary),
                  ),
                ),
                Icon(
                  _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 18,
                  color: AppColors.textTertiary,
                ),
              ],
            ),
            if (_open) ...[
              const SizedBox(height: 6),
              _Mono(widget.text.replaceFirst(RunWatchdog.watchdogTag, '').trim(), maxLines: 40, small: true),
            ],
          ],
        ),
      ),
    );
  }
}

class _Mono extends StatelessWidget {
  final String text;
  final int maxLines;
  final bool small;
  const _Mono(this.text, {this.maxLines = 3, this.small = false});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(10)),
    child: Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: small ? 11.5 : 13,
        height: 1.35,
        color: AppColors.textSecondary,
      ),
    ),
  );
}
