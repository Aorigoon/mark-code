import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/settings_ui.dart' show GlassScope, glassCardDecoration;

/// Rounded surface card with an optional title row and trailing widget.
class MonitorCard extends StatelessWidget {
  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const MonitorCard({
    super.key,
    this.title,
    this.icon,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 18),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: GlassScope.of(context)
          ? glassCardDecoration(radius: 22)
          : BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.border, width: 0.5),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Row(
              children: [
                if (icon != null) ...[Icon(icon, size: 17, color: AppColors.textSecondary), const SizedBox(width: 8)],
                Expanded(
                  child: Text(
                    title!,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 14),
          ],
          child,
        ],
      ),
    );
  }
}

/// Large figure with a small caption, e.g. "42%" / "CPU".
class BigStat extends StatelessWidget {
  final String value;
  final String label;
  final String? sub;
  final Color? color;

  const BigStat({super.key, required this.value, required this.label, this.sub, this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(color: AppColors.textTertiary, fontSize: 12, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: color ?? AppColors.textPrimary,
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.8,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (sub != null) ...[
          const SizedBox(height: 2),
          Text(sub!, style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
        ],
      ],
    );
  }
}

/// Thin rounded meter. [fraction] is clamped to 0..1.
class MeterBar extends StatelessWidget {
  final double fraction;
  final double height;
  final Color? color;

  const MeterBar({super.key, required this.fraction, this.height = 8, this.color});

  @override
  Widget build(BuildContext context) {
    final f = fraction.isNaN ? 0.0 : fraction.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(child: Container(color: AppColors.surfaceHigh)),
            FractionallySizedBox(
              widthFactor: f,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                decoration: BoxDecoration(
                  color: color ?? AppColors.textPrimary,
                  borderRadius: BorderRadius.circular(height),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Label · value meter row ("Internal  48.2 / 128 GB" + bar).
class MeterRow extends StatelessWidget {
  final String label;
  final String value;
  final double fraction;
  final Color? color;

  const MeterRow({super.key, required this.label, required this.value, required this.fraction, this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label, style: TextStyle(color: AppColors.textPrimary, fontSize: 14)),
              ),
              Text(
                value,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          MeterBar(fraction: fraction, color: color),
        ],
      ),
    );
  }
}

/// Key/value line used in the info cards.
class InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Widget? leading;

  const InfoRow(this.label, this.value, {super.key, this.leading});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          SizedBox(
            width: 118,
            child: Text(label, style: TextStyle(color: AppColors.textTertiary, fontSize: 13)),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small status dot (success / warning / danger / idle).
class StatusDot extends StatelessWidget {
  final Color color;
  final double size;
  const StatusDot(this.color, {super.key, this.size = 8});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Muted rounded pill ("Live", "Charging", "Estimated").
class MonitorPill extends StatelessWidget {
  final String text;
  final Widget? leading;
  const MonitorPill(this.text, {super.key, this.leading});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Text(
            text,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Line chart over a fixed window (values 0..[maxValue]); newest on the right.
class Sparkline extends StatelessWidget {
  final List<double> values;
  final int capacity;
  final double maxValue;
  final double height;

  const Sparkline({super.key, required this.values, this.capacity = 60, this.maxValue = 100, this.height = 72});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _SparklinePainter(values, capacity, maxValue)),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final int capacity;
  final double maxValue;

  _SparklinePainter(this.values, this.capacity, this.maxValue);

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = AppColors.border
      ..strokeWidth = 0.5;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (values.length < 2) return;
    final step = size.width / math.max(1, capacity - 1);
    final start = size.width - (values.length - 1) * step;
    final max = maxValue <= 0 ? 1.0 : maxValue;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = start + i * step;
      final y = size.height - (values[i].clamp(0, max) / max) * (size.height - 2) - 1;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(start, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.textPrimary.withValues(alpha: 0.18), AppColors.textPrimary.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.textPrimary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final last = Offset(size.width, size.height - (values.last.clamp(0, max) / max) * (size.height - 2) - 1);
    canvas.drawCircle(last, 3, Paint()..color = AppColors.textPrimary);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) => true;
}

/// Ring gauge for battery level.
class RingGauge extends StatelessWidget {
  final double fraction;
  final String center;
  final double size;
  final Color? color;

  const RingGauge({super.key, required this.fraction, required this.center, this.size = 84, this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(fraction.clamp(0.0, 1.0), color ?? AppColors.textPrimary),
        child: Center(
          child: Text(
            center,
            style: TextStyle(color: AppColors.textPrimary, fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double fraction;
  final Color color;
  _RingPainter(this.fraction, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(5);
    canvas.drawArc(
      r,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = AppColors.surfaceHigh
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7,
    );
    canvas.drawArc(
      r,
      -math.pi / 2,
      math.pi * 2 * fraction,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 7,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.fraction != fraction || old.color != color;
}

String formatBytes(num? bytes, {int digits = 1}) {
  if (bytes == null) return '—';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var u = 0;
  while (v >= 1024 && u < units.length - 1) {
    v /= 1024;
    u++;
  }
  return '${v.toStringAsFixed(u == 0 ? 0 : digits)} ${units[u]}';
}

String formatDuration(Duration? d) {
  if (d == null) return '—';
  final days = d.inDays;
  final h = d.inHours % 24;
  final m = d.inMinutes % 60;
  if (days > 0) return '${days}d ${h}h ${m}m';
  if (h > 0) return '${h}h ${m}m';
  return '${m}m ${d.inSeconds % 60}s';
}
