import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/custom_theme.dart';
import 'package:love_app/models/xmas_tree_geometry.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/xmas/tree_draw.dart';

/// Цвета темы и рисунок ёлки для макета плитки «Ёлка» на главной.
/// В общий прогон не входит:
///   flutter test test/goldens/xmas_tile_tokens_preview.dart
/// Пишет `build/xmas-tile/tokens.json` и `tree_<стиль>.png` (прозрачный фон).
void main() {
  test('цвета темы и ёлка для макета', () async {
    final out = Directory('build/xmas-tile')..createSync(recursive: true);
    String hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    final tokens = <String, Object>{};
    for (final id in const [0, 27]) {
      for (final b in Brightness.values) {
        final t = buildAppTheme(paletteFor(id, const []), b);
        final cs = ProfileTheme.schemeFor(t);
        tokens['theme$id-${b.name}'] = {
          'surface': hex(cs.surface),
          'surfaceContainer': hex(cs.surfaceContainer),
          'primary': hex(cs.primary),
          'onPrimary': hex(cs.onPrimary),
          'primaryContainer': hex(cs.primaryContainer),
          'onPrimaryContainer': hex(cs.onPrimaryContainer),
          'secondaryContainer': hex(cs.secondaryContainer),
          'tertiary': hex(cs.tertiary),
          'tertiaryContainer': hex(cs.tertiaryContainer),
          'onTertiaryContainer': hex(cs.onTertiaryContainer),
          'onSurface': hex(cs.onSurface),
          'onSurfaceVariant': hex(cs.onSurfaceVariant),
        };
      }
    }
    File('${out.path}/tokens.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(tokens));
    const size = 600.0;
    for (final kind in const ['fir', 'snowy']) {
      final pics = xtTreePictures(kind, kXtYaw, garland: true);
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec)
        ..scale(size / 116)
        ..translate(8, 8);
      for (final part in const ['base', 't3', 't2', 't1', 't0', 'star']) {
        c.drawPicture(pics.layers[part]!);
      }
      final img = await rec.endRecording().toImage(size.toInt(), size.toInt());
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('${out.path}/tree_$kind.png').writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}
