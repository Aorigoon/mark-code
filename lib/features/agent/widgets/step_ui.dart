import 'dart:convert';
import '../../../core/brand.dart';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/opencode/models/models.dart';
import 'markdown_text.dart';

part 'step_plan.dart';
part 'step_text.dart';
part 'step_activity.dart';

// ---------------------------------------------------------------- step titles

String _base(String p) {
  final s = p.split('/').where((x) => x.isNotEmpty);
  return s.isEmpty ? p : s.last;
}

String _clip(String s, [int max = 48]) {
  final one = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return one.length > max ? '${one.substring(0, max)}…' : one;
}

const _activeVerbs = {
  'Ran': 'Running',
  'Read': 'Reading',
  'Created': 'Creating',
  'Edited': 'Editing',
  'Searched': 'Searching',
  'Listed': 'Listing',
  'Updated': 'Updating',
  'Used': 'Using',
  'Started': 'Starting',
  'Fetched': 'Fetching',
  'Scheduled': 'Scheduling',
  'Added': 'Adding',
  'Asked': 'Asking',
};

/// Short human title for a tool call ("Ran npm install", "Edited App.jsx").
String stepTitle(OcToolPart p) => brandStep(_stepTitle(p));

String _stepTitle(OcToolPart p) {
  final i = p.input;
  String s(String k) => asString(i[k]);
  final done = switch (p.tool) {
    'bash' => s('description').isNotEmpty ? s('description') : 'Ran ${_clip(s('command'), 40)}',
    'read' => 'Read ${_base(s('filePath'))}',
    'write' => 'Created ${_base(s('filePath'))}',
    'edit' || 'multiedit' => 'Edited ${_base(s('filePath'))}',
    'apply_patch' || 'patch' => 'Edited files',
    'glob' => 'Searched files for ${_clip(s('pattern'), 30)}',
    'grep' => 'Searched code for "${_clip(s('pattern'), 28)}"',
    'list' => 'Listed ${_base(s('path').isEmpty ? '.' : s('path'))}',
    'websearch' => 'Searched the web for "${_clip(s('query'), 30)}"',
    'webfetch' => 'Read ${Uri.tryParse(s('url'))?.host ?? 'a web page'}',
    'wikipedia' => s('action') == 'summary' || s('action') == 'article'
        ? 'Read Wikipedia: ${_clip(s('query'), 34)}'
        : 'Searched Wikipedia for "${_clip(s('query'), 30)}"',
    'todowrite' || 'todoread' => 'Updated the plan',
    'task' => 'Helper: ${_clip(s('description'), 40)}',
    'skill' => 'Used skill ${s('name')}',
    'connect_provider' => 'Asked to connect ${s('provider')}',
    'schedule_task' => 'Scheduled "${_clip(s('name'), 30)}"',
    'mark_tools' => switch (s('action')) {
      'create' => 'Made tool ${s('name')}',
      'read' => 'Opened tool ${s('name')}',
      'delete' => 'Deleted tool ${s('name')}',
      _ => 'Looked at tools',
    },
    'chats' => switch (s('action')) {
      'read' => 'Read another chat',
      'search' => 'Searched chats for "${_clip(s('query'), 28)}"',
      _ => 'Looked at your chats',
    },
    'wake_alarms' => s('action') == 'clear' ? 'Safety alarms off' : 'Safety alarms set',
    'create_automation' => 'Automation "${_clip(s('name'), 30)}"',
    'add_mcp' => 'Added MCP server ${s('name')}',
    'set_watchdog' => i['reset'] == true ? 'Reset the watchdog' : 'Set watchdog limits',
    'add_provider' => 'Added provider ${s('name').isEmpty ? s('id') : s('name')}',
    'start_server' => 'Started server${i['port'] != null ? ' on port ${i['port']}' : ''}',
    _ => 'Used ${p.tool}',
  };
  if (!p.isActive) return done;
  if (p.tool == 'bash' && s('description').isNotEmpty) return '${s('description')}…';
  final first = done.split(' ').first;
  final active = _activeVerbs[first];
  return active == null ? done : '$active${done.substring(first.length)}';
}

/// "1m 11s" / "45s".
String formatDuration(Duration d) {
  if (d.inSeconds < 60) return '${d.inSeconds < 1 ? 1 : d.inSeconds}s';
  if (d.inMinutes < 60) return '${d.inMinutes}m ${d.inSeconds % 60}s';
  return '${d.inHours}h ${d.inMinutes % 60}m';
}

// ---------------------------------------------------------------- shimmer

/// Soft moving highlight over its child (the running step).
class Shimmer extends StatefulWidget {
  final Widget child;
  final bool enabled;
  const Shimmer({super.key, required this.child, this.enabled = true});

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _c.repeat();
  }

  @override
  void didUpdateWidget(Shimmer old) {
    super.didUpdateWidget(old);
    if (widget.enabled && !_c.isAnimating) _c.repeat();
    if (!widget.enabled && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    // Perf: the shimmer repaints only itself, not the whole chat list.
    return RepaintBoundary(child: AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = _c.value * 3 - 1; // -1 .. 2
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: const [Color(0xFF8A8A90), Color(0xFFFFFFFF), Color(0xFF8A8A90)],
            stops: [(t - 0.35).clamp(0.0, 1.0), t.clamp(0.0, 1.0), (t + 0.35).clamp(0.0, 1.0)],
          ).createShader(rect),
          child: child,
        );
      },
    ));
  }
}

// ---------------------------------------------------------------- working

/// Small white dot that softly breathes (scale + opacity). Monochrome.
class PulseDot extends StatefulWidget {
  final double size;
  const PulseDot({super.key, this.size = 8});

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeInOut);
    // Perf: the breathing dot repaints only itself.
    return RepaintBoundary(child: SizedBox(
      width: widget.size * 1.6,
      height: widget.size * 1.6,
      child: Center(
        child: AnimatedBuilder(
          animation: curve,
          builder: (context, _) {
            final v = curve.value;
            return Opacity(
              opacity: 0.35 + 0.65 * v,
              child: Transform.scale(
                scale: 0.75 + 0.35 * v,
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(color: AppColors.textPrimary, shape: BoxShape.circle),
                ),
              ),
            );
          },
        ),
      ),
    ));
  }
}

/// Minimal monochrome "working" line: a breathing dot and shimmering grey text.
class WorkingIndicator extends StatelessWidget {
  final String label;
  final double fontSize;
  const WorkingIndicator({super.key, this.label = 'Working…', this.fontSize = 15});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        const PulseDot(size: 7),
        const SizedBox(width: 8),
        Flexible(
          child: Shimmer(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: fontSize, color: AppColors.textSecondary)),
          ),
        ),
      ]);
}

// ---------------------------------------------------------------- step line

/// One light checklist line: status icon · short title · chevron.
class StepLine extends StatelessWidget {
  final String title;
  final ToolStatus status;
  final IconData? icon;
  final VoidCallback? onTap;
  const StepLine({super.key, required this.title, required this.status, this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    final running = status == ToolStatus.running || status == ToolStatus.pending;
    final Widget leading = switch (status) {
      ToolStatus.pending || ToolStatus.running => const SizedBox(
          width: 18,
          height: 18,
          child: Padding(padding: EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 1.6)),
        ),
      ToolStatus.completed => const _CheckCircle(),
      ToolStatus.error => const Icon(Icons.error_outline_rounded, size: 18, color: AppColors.danger),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          leading,
          const SizedBox(width: 12),
          if (icon != null) ...[Icon(icon, size: 15, color: AppColors.textTertiary), const SizedBox(width: 6)],
          Expanded(
            child: Shimmer(
              enabled: running,
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15, color: running ? AppColors.textPrimary : AppColors.textSecondary, height: 1.3)),
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textTertiary),
        ]),
      ),
    );
  }
}

class _CheckCircle extends StatelessWidget {
  final bool filled = true;
  const _CheckCircle();

  @override
  Widget build(BuildContext context) => Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: filled ? const Color(0xFF3A3A40) : Colors.transparent,
          shape: BoxShape.circle,
          border: filled ? null : Border.all(color: const Color(0xFF4A4A50), width: 1.3),
        ),
        child: filled ? const Icon(Icons.check_rounded, size: 12, color: Color(0xFFD8D8DC)) : null,
      );
}
