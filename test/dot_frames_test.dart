import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/core/widgets/cat_pet.dart';
import 'package:termoox/features/home_widgets/widget_frames.dart';

/// Dot-matrix frames. CAT_OUT=dir also writes the fallback drawables.
void main() {
  test('dots', () async {
    final loader = FontLoader(kAppFontFamily);
    for (final p in Directory('assets/fonts').listSync().map((e) => e.path).where((p) => p.contains('Schibsted'))) {
      loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
    }
    await loader.load();
    final out = Platform.environment['CAT_OUT'];
    const fw = WidgetFrames.dotCols * WidgetFrames.dotCell, fh = WidgetFrames.dotRows * WidgetFrames.dotCell;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(Rect.fromLTWH(0, 0, fw * 2.0, fh * 4.0), Paint()..color = Colors.black);
    for (final m in CatMood.values) {
      for (var i = 0; i < 8; i++) {
        final img = await WidgetFrames.dotFrame(m, i / 8, CatAccessory.none, const Color(0xFFF4F4F6));
        if (i < 2) c.drawImage(img, Offset(i * fw.toDouble(), m.index * fh.toDouble()), Paint());
        if (out != null) {
          final b = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$out/mark_dot_${m.name}_$i.png').writeAsBytesSync(b!.buffer.asUint8List());
        }
      }
    }
    final img = await rec.endRecording().toImage(fw * 2, fh * 4);
    final b = await img.toByteData(format: ui.ImageByteFormat.png);
    File('/tmp/shot/dot_sheet.png').writeAsBytesSync(b!.buffer.asUint8List());
  });
}
