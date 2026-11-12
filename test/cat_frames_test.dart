import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/core/widgets/cat_pet.dart';

/// Renders the widget cat frames. CAT_OUT=dir writes drawable PNGs too.
void main() {
  test('frames', () async {
    const px = 240.0;
    final out = Platform.environment['CAT_OUT'];
    const n = 8;
    final rec = ui.PictureRecorder();
    final sheet = Canvas(rec);
    sheet.drawRect(const Rect.fromLTWH(0, 0, px * n, px * 4 * 2), Paint()..color = const Color(0xFF2B2140));
    for (final m in CatMood.values) {
      for (var i = 0; i < n; i++) {
        for (final (row, coat) in [(0, CatCoat.values[(i + m.index) % CatCoat.values.length]), (1, CatCoat.values[(i + 3) % CatCoat.values.length])]) {
          sheet.save();
          sheet.translate(i * px, (m.index * 2 + row) * px);
          CatPainter(mood: m, coat: coat, accessory: CatAccessory.values[(i + row) % CatAccessory.values.length], t: i / n).paint(sheet, const Size(px, px));
          sheet.restore();
        }
        if (out != null) {
          final r = ui.PictureRecorder();
          CatPainter(mood: m, coat: CatCoat.ginger, t: i / n).paint(Canvas(r), const Size(px, px));
          final img = await r.endRecording().toImage(px.toInt(), px.toInt());
          final b = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$out/mark_cat_${m.name}_$i.png').writeAsBytesSync(b!.buffer.asUint8List());
        }
      }
    }
    final img = await rec.endRecording().toImage((px * n).toInt(), (px * 8).toInt());
    final b = await img.toByteData(format: ui.ImageByteFormat.png);
    File('/tmp/shot/cat_sheet.png').writeAsBytesSync(b!.buffer.asUint8List());
  });
}
