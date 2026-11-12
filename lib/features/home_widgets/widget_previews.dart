import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/widgets/cat_pet.dart';
import '../../core/widgets/pet_characters.dart';
import 'widget_frames.dart';
import 'widget_prefs.dart';

/// Font family used to preview a [WidgetFont] (the widget uses the same Android families).
String? widgetFontFamily(WidgetFont f) => switch (f) {
      WidgetFont.clean => null,
      WidgetFont.serif => 'serif',
      WidgetFont.mono => 'monospace',
      WidgetFont.condensed => 'sans-serif-condensed',
      WidgetFont.playful => 'casual',
    };

/// The widget's rounded background (mirrors MarkWidgets.bgBitmap in MuiNative.kt).
BoxDecoration widgetDecoration(WidgetDesign d, {double radius = 28}) {
  final r = BorderRadius.circular(radius);
  final edge = d.darkText
      ? const Color(0x14000000)
      : (d.bgClear ? const Color(0x33FFFFFF) : const Color(0x22FFFFFF));
  if (d.bgClear) return BoxDecoration(borderRadius: r, border: Border.all(color: edge));
  return BoxDecoration(
    borderRadius: r,
    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [d.colorA, d.colorB]),
    border: Border.all(color: edge, width: 0.8),
  );
}

String moodLabel(CatMood m) => switch (m) {
      CatMood.sleep => 'Sleeping',
      CatMood.work => 'Working',
      CatMood.ask => 'Needs you',
      CatMood.done => 'All done',
    };

/// Any layout of [design] in [mood], as it looks on the home screen.
class WidgetPreview extends StatelessWidget {
  final WidgetDesign design;
  final CatMood mood;
  final bool animate;
  const WidgetPreview({super.key, required this.design, this.mood = CatMood.work, this.animate = true});

  @override
  Widget build(BuildContext context) => switch (design.layout) {
        WidgetLayout.card => CardWidgetPreview(design: design, mood: mood, animate: animate),
        WidgetLayout.mini => MiniWidgetPreview(design: design, mood: mood, animate: animate),
        WidgetLayout.dot => DotWidgetPreview(design: design, mood: mood, animate: animate),
      };
}

/// A preview drawn at its natural size and scaled down to fit (thumbnails).
class ScaledWidgetPreview extends StatelessWidget {
  final WidgetDesign design;
  final CatMood mood;
  final bool animate;
  const ScaledWidgetPreview({super.key, required this.design, this.mood = CatMood.work, this.animate = false});

  static Size natural(WidgetLayout l) => switch (l) {
        WidgetLayout.card => const Size(360, 196),
        WidgetLayout.mini => const Size(170, 170),
        WidgetLayout.dot => const Size(360, 194),
      };

  @override
  Widget build(BuildContext context) {
    final s = natural(design.layout);
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        width: s.width,
        height: s.height,
        child: WidgetPreview(design: design, mood: mood, animate: animate),
      ),
    );
  }
}

/// Card widget: character + status + New chat / Open / Stop (res/layout/mui_widget.xml).
class CardWidgetPreview extends StatelessWidget {
  final WidgetDesign design;
  final CatMood mood;
  final bool animate;
  const CardWidgetPreview({super.key, required this.design, required this.mood, this.animate = true});

  @override
  Widget build(BuildContext context) {
    final d = design;
    final ff = widgetFontFamily(d.font);
    final fg = d.textColor;
    final details = d.details;
    final (title, sub) = switch (mood) {
      CatMood.sleep => (d.idleTitle.trim().isEmpty ? WidgetDesign.defaultIdleTitle : d.idleTitle,
          d.idleSub.trim().isEmpty ? WidgetDesign.defaultIdleSub : d.idleSub),
      CatMood.work => ('Working…', details ? 'Build the Flutter login screen' : 'Mark is on it'),
      CatMood.ask => ('Needs you', details ? 'Allow git push to main?' : 'Open Mark to answer'),
      CatMood.done => ('All done!', details ? 'APK built and pushed to GitHub' : 'Tap to see the result'),
    };
    Widget pill(String t) => Expanded(
          child: Container(
            height: 34,
            margin: const EdgeInsets.only(right: 6),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: d.darkText ? const Color(0x14000000) : const Color(0x26FFFFFF),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
          ),
        );
    return Container(
      height: 196,
      padding: const EdgeInsets.all(10),
      decoration: widgetDecoration(d),
      child: Column(children: [
        Expanded(
          child: Row(children: [
            PetView(
                kind: d.pet,
                mood: mood,
                coat: d.coat,
                custom: d.customColors,
                accessory: d.accessory,
                size: 124,
                animate: animate),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.label.trim().isEmpty ? WidgetDesign.defaultLabel : d.label.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11, letterSpacing: 1.6, fontWeight: FontWeight.w800, color: fg.withValues(alpha: 0.55))),
                  const SizedBox(height: 4),
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: ff, fontSize: 20, fontWeight: FontWeight.w800, color: fg)),
                  const SizedBox(height: 4),
                  Text(sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: ff, fontSize: 13, height: 1.3, color: fg.withValues(alpha: 0.72))),
                ],
              ),
            ),
          ]),
        ),
        Row(children: [
          pill('＋ New chat'),
          if (mood != CatMood.sleep) pill('Open'),
          if (mood == CatMood.work) pill('■ Stop'),
        ]),
      ]),
    );
  }
}

/// Mini widget: the character and one word (res/layout/mark_mini_widget.xml).
class MiniWidgetPreview extends StatelessWidget {
  final WidgetDesign design;
  final CatMood mood;
  final bool animate;
  const MiniWidgetPreview({super.key, required this.design, required this.mood, this.animate = true});

  @override
  Widget build(BuildContext context) {
    final d = design;
    final word = switch (mood) {
      CatMood.sleep => d.idleTitle.trim().isEmpty ? WidgetDesign.defaultIdleTitle : d.idleTitle,
      CatMood.work => 'Working…',
      CatMood.ask => 'Needs you',
      CatMood.done => 'All done!',
    };
    return Container(
      width: 170,
      height: 170,
      padding: const EdgeInsets.all(8),
      decoration: widgetDecoration(d),
      child: Column(children: [
        Expanded(
          child: PetView(
              kind: d.pet,
              mood: mood,
              coat: d.coat,
              custom: d.customColors,
              accessory: d.accessory,
              size: 130,
              animate: animate),
        ),
        Text(word,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: d.textColor)),
      ]),
    );
  }
}

/// Dot-matrix widget: the same LED frames the widget flips through. Frames
/// are cached per character / mood / accessory so grids and the editor do
/// not redraw them on every rebuild.
class DotWidgetPreview extends StatefulWidget {
  final WidgetDesign design;
  final CatMood mood;
  final bool animate;
  const DotWidgetPreview({super.key, required this.design, required this.mood, this.animate = true});

  @override
  State<DotWidgetPreview> createState() => _DotWidgetPreviewState();
}

class _DotWidgetPreviewState extends State<DotWidgetPreview> {
  static final _cache = <String, List<Float32List>>{};
  List<Float32List> _frames = const [];
  int _i = 0;
  Timer? _t;
  int _req = 0;

  String get _key => '${widget.design.pet.name}|${widget.mood.name}|${widget.design.accessory.name}|${widget.animate}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(DotWidgetPreview old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood ||
        old.design.accessory != widget.design.accessory ||
        old.design.pet != widget.design.pet ||
        old.animate != widget.animate) {
      _load();
    }
  }

  Future<void> _load() async {
    final id = ++_req;
    final key = _key;
    var out = _cache[key];
    if (out == null) {
      out = <Float32List>[];
      final n = widget.animate ? WidgetFrames.frames : 1;
      for (var i = 0; i < n; i++) {
        out.add(await WidgetFrames.dotLevels(
            widget.mood, widget.animate ? i / WidgetFrames.frames : 0.25, widget.design.accessory,
            pet: widget.design.pet));
      }
      if (_cache.length > 12) _cache.remove(_cache.keys.first);
      _cache[key] = out;
    }
    if (!mounted || id != _req) return;
    _t?.cancel();
    setState(() {
      _frames = out!;
      _i = 0;
    });
    if (widget.animate && _frames.length > 1) {
      _t = Timer.periodic(Duration(milliseconds: WidgetFrames.intervalMs(widget.mood)), (_) {
        // Timers do not pause with tickers: skip work while the route is covered.
        if (mounted && TickerMode.getValuesNotifier(context).value.enabled) setState(() => _i = (_i + 1) % _frames.length);
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.design;
    final sub = switch (widget.mood) {
      CatMood.sleep => (d.idleSub.trim().isEmpty ? WidgetDesign.defaultIdleSub : d.idleSub).toLowerCase(),
      CatMood.work => d.details ? 'Build the Flutter login screen' : 'Mark is on it',
      CatMood.ask => d.details ? 'Allow git push to main?' : 'Open Mark to answer',
      CatMood.done => d.details ? 'APK built and pushed to GitHub' : 'Tap to see the result',
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF050505),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0x1AFFFFFF)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AspectRatio(
          aspectRatio: WidgetFrames.dotCols / WidgetFrames.dotRows,
          child: _frames.isEmpty
              ? const SizedBox()
              : CustomPaint(painter: _DotPainter(_frames[_i % _frames.length], Color(d.dotArgb))),
        ),
        const SizedBox(height: 6),
        Text(sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: Color(0x80FFFFFF))),
      ]),
    );
  }
}

class _DotPainter extends CustomPainter {
  final Float32List levels;
  final Color color;
  _DotPainter(this.levels, this.color);

  @override
  void paint(Canvas canvas, Size size) =>
      WidgetFrames.paintDots(canvas, levels, color, size.width / WidgetFrames.dotCols);

  @override
  bool shouldRepaint(_DotPainter o) => o.levels != levels || o.color != color;
}
