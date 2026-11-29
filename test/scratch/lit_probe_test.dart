import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/xmas_tree_geometry.dart';
import 'package:love_app/widgets/xmas/tree_draw.dart';

void main() {
  test('вечерняя ёлка вектором', () async {
    for (final lit in [false, true]) {
      final pics = xtTreePictures('fir', kXtYaw, garland: true, lit: lit);
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      c.drawColor(const ui.Color(0xFF2A1E1A), ui.BlendMode.src);
      c.scale(1100 / 116);
      c.translate(8, 8);
      for (final part in const ['base', 't3', 't2', 't1', 't0', 'star']) {
        c.drawPicture(pics.layers[part]!);
      }
      final img = await rec.endRecording().toImage(1100, 1100);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('build/lit_$lit.png').writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}
