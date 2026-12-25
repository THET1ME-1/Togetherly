// Края слоёв ёлки числами: `flutter test test/tools/tree_bounds.dart`
// переписывает lib/widgets/xmas/tree_bounds.dart. Нужен после любой правки
// рисунка ёлки; забыли — покраснеет test/widgets/xmas_tree_bounds_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/xmas/tree_raster.dart';

void main() {
  test('края слоёв ёлки', () async {
    final out = StringBuffer("""
// Собран test/tools/tree_bounds.dart — руками не править.
import 'dart:ui' show Rect;

/// Края слоёв ёлки в единицах холста: `вид|гирлянда|слой`. Рисунок не
/// меняется, поэтому на телефоне их не меряют: замер — 18 рисований с чтением
/// точек с видеочипа — стоил паузы при каждом входе (25.12.2026).
const Map<String, Rect> kXtLayerBounds = {
""");
    for (final kind in const ['fir', 'snowy']) {
      for (final garland in const [true, false]) {
        final b = await XtTreeRaster.debugMeasured(kind, garland);
        for (final part in b.keys.toList()..sort()) {
          final r = b[part]!;
          String n(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';
          out.writeln("  '$kind|$garland|$part': Rect.fromLTRB(${n(r.left)}, ${n(r.top)}, ${n(r.right)}, ${n(r.bottom)}),");
        }
      }
    }
    out.writeln('};');
    File('lib/widgets/xmas/tree_bounds.dart').writeAsStringSync(out.toString());
  });
}
