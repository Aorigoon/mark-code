import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/cat_pet.dart';
import '../../core/widgets/pet_characters.dart';
import 'widget_prefs.dart';

/// Renders the frames the home-screen widgets flip through (ViewFlipper,
/// [frames] images per mood): the chosen character itself, and the dot-matrix
/// version (character + mood word drawn as LED dots, like a phone's
/// back-panel display). The background, text and colours are drawn natively.
class WidgetFrames {
  WidgetFrames._();

  static const frames = 8;
  static const px = 240;

  /// Dot grid of the matrix widget (columns x rows) and its PNG size.
  static const dotCols = 76, dotRows = 32, dotCell = 8;

  /// Bump when the painters change so old frames are redrawn.
  static const _version = 3;

  /// Frame interval in ms for each mood (one loop = [frames] images).
  static int intervalMs(CatMood m) => CatPainter.loop(m).inMilliseconds ~/ frames;

  static String moodWord(CatMood m) => switch (m) {
        CatMood.sleep => 'SLEEP',
        CatMood.work => 'WORKING',
        CatMood.ask => 'NEED YOU',
        CatMood.done => 'DONE!',
      };

  /// Folder with `<mood>_<i>.png` and `dot_<mood>_<i>.png` for this design
  /// (keyed by character, coat colours, accessory and LED colour).
  static Future<String> ensure(WidgetDesign d) async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/widget_frames/v${_version}_${d.frameKey}');
    final marker = File('${dir.path}/.ok');
    if (marker.existsSync()) return dir.path;
    dir.createSync(recursive: true);
    for (final m in CatMood.values) {
      for (var i = 0; i < frames; i++) {
        final rec = ui.PictureRecorder();
        petPainter(kind: d.pet, mood: m, coat: d.coat, custom: d.customColors, accessory: d.accessory, t: i / frames)
            .paint(Canvas(rec), Size(px.toDouble(), px.toDouble()));
        await _save(await rec.endRecording().toImage(px, px), '${dir.path}/${m.name}_$i.png');
        final dots = await dotFrame(m, i / frames, d.accessory, Color(d.dotArgb), pet: d.pet);
        await _save(dots, '${dir.path}/dot_${m.name}_$i.png');
      }
    }
    await marker.writeAsString('ok');
    for (final e in Directory('${base.path}/widget_frames').listSync()) {
      if (e.path != dir.path) {
        try {
          e.deleteSync(recursive: true);
        } catch (_) {}
      }
    }
    return dir.path;
  }

  static Future<void> _save(ui.Image img, String path) async {
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (png != null) await File(path).writeAsBytes(png.buffer.asUint8List());
  }

  /// Brightness of each dot (0..1), row by row: the cat on the left, the mood
  /// word on the right, sampled down to the [dotCols] x [dotRows] grid.
  static Future<Float32List> dotLevels(CatMood m, double t, CatAccessory acc, {PetKind pet = PetKind.cat}) async {
    const s = 4; // supersampling per dot
    final w = dotCols * s, h = dotRows * s;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    // Cat in white silhouette with its features dark: use luminance of a white cat.
    c.save();
    c.translate(0, 0);
    (pet == PetKind.cat
            ? CatPainter(mood: m, coat: CatCoat.white, accessory: acc, t: t)
            : petPainter(kind: pet, mood: m, custom: petWhite(pet), accessory: acc, t: t))
        .paint(c, Size(h.toDouble(), h.toDouble()));
    c.restore();
    final room = w - h - 6.0;
    TextPainter word(double size) => TextPainter(
          text: TextSpan(
            text: moodWord(m),
            style: TextStyle(
                fontFamily: kAppFontFamily, fontSize: size, fontWeight: FontWeight.w900, color: const Color(0xFFFFFFFF)),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
    var tp = word(h * 0.34);
    if (tp.width > room) tp = word(h * 0.34 * room / tp.width);
    // The word bobs with the dance and blinks while waiting for the user.
    final hide = m == CatMood.ask && t >= 0.5;
    final dy = m == CatMood.done ? (t < 0.5 ? -s.toDouble() : s.toDouble()) : 0.0;
    if (!hide) tp.paint(c, Offset(h + 4.0, (h - tp.height) / 2 + dy));
    final img = await rec.endRecording().toImage(w, h);
    final data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    img.dispose();
    final out = Float32List(dotCols * dotRows);
    for (var y = 0; y < dotRows; y++) {
      for (var x = 0; x < dotCols; x++) {
        var dark = 0, fill = 0;
        for (var yy = 0; yy < s; yy++) {
          for (var xx = 0; xx < s; xx++) {
            final o = ((y * s + yy) * w + x * s + xx) * 4;
            if (data.getUint8(o + 3) < 110) continue;
            final lum = (data.getUint8(o) * 0.3 + data.getUint8(o + 1) * 0.59 + data.getUint8(o + 2) * 0.11) / 255;
            lum < 0.5 ? dark++ : fill++;
          }
        }
        // Outlines, eyes and letters glow; the fur is a dim glow; empty is off.
        final n = s * s;
        final isText = x * s >= h;
        out[y * dotCols + x] = isText
            ? (fill / n > 0.35 ? 1.0 : 0.0)
            : (dark / n > 0.18 ? 1.0 : (fill / n > 0.5 ? 0.35 : 0.0));
      }
    }
    return out;
  }

  /// One LED frame: lit dots in [color], unlit dots faint.
  static Future<ui.Image> dotFrame(CatMood m, double t, CatAccessory acc, Color color, {PetKind pet = PetKind.cat}) async {
    final lv = await dotLevels(m, t, acc, pet: pet);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    paintDots(c, lv, color, dotCell.toDouble());
    return rec.endRecording().toImage(dotCols * dotCell, dotRows * dotCell);
  }

  static void paintDots(Canvas c, Float32List lv, Color color, double cell) {
    final off = Paint()..color = color.withValues(alpha: 0.07);
    final on = Paint();
    final glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
    for (var y = 0; y < dotRows; y++) {
      for (var x = 0; x < dotCols; x++) {
        final v = lv[y * dotCols + x];
        final o = Offset((x + 0.5) * cell, (y + 0.5) * cell);
        if (v < 0.2) {
          c.drawCircle(o, cell * 0.32, off);
        } else {
          final k = v >= 0.5 ? 1.0 : 0.38;
          glow.color = color.withValues(alpha: 0.35 * k);
          c.drawCircle(o, cell * 0.5, glow);
          on.color = color.withValues(alpha: k);
          c.drawCircle(o, cell * 0.36, on);
        }
      }
    }
  }
}
