import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/theme/app_palettes.dart';

/// Снег, листопад и узор темы не теряются от переключателя «AMOLED-чёрный»
/// (письмо 08.12.2026, Android 1.46: тема «Новый год» стоит у обоих в паре,
/// а снега на главной нет). С AMOLED тема собиралась по формуле, и всё, что
/// нарисовано у темы руками поверх цветов, из неё выпадало. Причём AMOLED
/// срабатывал и в светлом режиме, где он ничего не красит.
void main() {
  Palette byName(String name) => kPalettes.firstWhere((p) => p.name == name);

  for (final b in Brightness.values) {
    for (final amoled in [false, true]) {
      test('«Новый год», $b, AMOLED $amoled: снег на месте', () {
        final t = buildAppTheme(byName('Новый год'), b, amoled: amoled);
        expect(t.bgSnow, isNotNull);
      });

      test('«Уютная осень», $b, AMOLED $amoled: листопад на месте', () {
        final t = buildAppTheme(byName('Уютная осень'), b, amoled: amoled);
        expect(t.bgLeaves, isNotNull);
      });
    }
  }

  test('в светлом режиме AMOLED тему не меняет', () {
    for (final p in kPalettes) {
      final plain = buildAppTheme(p, Brightness.light);
      final withAmoled = buildAppTheme(p, Brightness.light, amoled: true);
      expect(withAmoled.bgGradient, plain.bgGradient, reason: p.name);
      expect(withAmoled.primary, plain.primary, reason: p.name);
    }
  });

  test('в тёмном режиме AMOLED по-прежнему чёрный', () {
    final t = buildAppTheme(byName('Новый год'), Brightness.dark, amoled: true);
    expect(t.bgGradient, everyElement(const Color(0xFF000000)));
  });
}
