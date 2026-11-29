import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';

/// Фон второстепенных экранов (`surfaceMuted`: календарь настроений, задания,
/// галереи) не должен совпадать со ступенями, на которых эти экраны рисуют
/// карточки, клетки и кнопки (`surfaceContainerHigh`, `…Highest`).
///
/// Владелец 29.11.2026 про календарь настроений в новогодней теме: «почти у
/// всех элементов нет фона». Фон был `#F6DCDA` — ровно `surfaceContainerHigh`,
/// а клетки на `Highest` отличались на 14 единиц. Так же было у «Уютной
/// осени» и у платных 20–24 в светлом режиме (там фон равен `Highest`).
/// У обычных палитр фон нейтральный `#F2F2F4`, до ступеней — 14 и больше.
///
/// Только светлый режим. В тёмном генератор у всех палитр ставит фон экранов
/// ровно в `Highest` — это отдельное решение (`surfaceMuted` там ещё и заливка
/// полей поверх фона), его не трогали.
void main() {
  double distance(Color a, Color b) => math.sqrt(math.pow((a.r - b.r) * 255, 2) +
      math.pow((a.g - b.g) * 255, 2) +
      math.pow((a.b - b.b) * 255, 2));

  for (final p in kPalettes) {
    for (final br in const [Brightness.light]) {
      if (p.darkOnly) continue;
      test('${p.index} ${p.name} ${br.name}: элементы видны на фоне экрана', () {
        final t = buildAppTheme(p, br);
        final s = ProfileTheme.schemeFor(t);
        expect(distance(t.surfaceMuted, s.surfaceContainerHigh), greaterThanOrEqualTo(12),
            reason: 'фон экрана сливается с surfaceContainerHigh');
        expect(distance(t.surfaceMuted, s.surfaceContainerHighest), greaterThanOrEqualTo(12),
            reason: 'фон экрана сливается с surfaceContainerHighest');
      });

      // Владелец 29.11.2026: «на других экранах то же самое исправь». В
      // новогодней `primaryContainer` (выбранный чип, выбранная плитка)
      // отличался от `High` (невыбранного) на 5,8 — выбор в «Желаниях» и
      // «Наших датах» было не разглядеть. У розовой — 16,4.
      test('${p.index} ${p.name} ${br.name}: выбранное отличается от невыбранного', () {
        final t = buildAppTheme(p, br);
        final s = ProfileTheme.schemeFor(t);
        expect(distance(s.primaryContainer, s.surfaceContainerHigh), greaterThanOrEqualTo(10),
            reason: 'primaryContainer сливается с surfaceContainerHigh');
      });
    }
  }
}
