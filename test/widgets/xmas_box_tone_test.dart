import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/xmas/tree_draw.dart';

/// Коробки под ёлкой в том же вечернем свете, что и хвоя (30.11.2026,
/// владелец: «ёлка офигенная, а коробки без освещения и не вписываются в
/// сцену»). Свет ёлки в точке — цветовая матрица: коробка тонируется готовой
/// картинкой при рисовании, без формулы на каждую грань.
void main() {
  double ch(List<double> m, int row, ui.Color c) =>
      (m[row * 5] * c.r + m[row * 5 + 1] * c.g + m[row * 5 + 2] * c.b + m[row * 5 + 3] * c.a) + m[row * 5 + 4] / 255;

  test('матрица света в точке даёт тот же цвет, что формула ёлки', () {
    const colors = [ui.Color(0xFFD8413B), ui.Color(0xFFF6E7C8), ui.Color(0xFF3C7A55), ui.Color(0xFF1E1A20)];
    // слева в тени, посередине, справа у камина, у самого низа
    const points = [(10.0, 95.0), (50.0, 100.0), (88.0, 92.0), (70.0, 105.0)];
    for (final (x, y) in points) {
      final m = xtEveningToneMatrix(x, y);
      for (final c in colors) {
        final want = xtEveningTone(c, x, y);
        expect(ch(m, 0, c).clamp(0.0, 1.0), closeTo(want.r, 0.01), reason: 'красный $c в ($x, $y)');
        expect(ch(m, 1, c).clamp(0.0, 1.0), closeTo(want.g, 0.01), reason: 'зелёный $c в ($x, $y)');
        expect(ch(m, 2, c).clamp(0.0, 1.0), closeTo(want.b, 0.01), reason: 'синий $c в ($x, $y)');
        expect(ch(m, 3, c), closeTo(c.a, 1e-9));
      }
    }
  });

  test('справа у камина коробка теплее и светлее, чем слева в тени', () {
    const paper = ui.Color(0xFFF2E6D0);
    final left = xtEveningTone(paper, 5, 98), right = xtEveningTone(paper, 92, 95);
    expect(right.r, greaterThan(left.r));
    expect(right.r - right.b, greaterThan(left.r - left.b));
  });
}
