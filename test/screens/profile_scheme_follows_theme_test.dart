import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/custom_theme.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';

/// Профиль и настройки красятся той же схемой, что всё приложение.
///
/// 29.11.2026 владелец: «настройки и профиль не меняют цвет от темы. В
/// новогодней теме всё красное, а настройки коричневые. И так все остальные
/// темы». Профиль считал схему сам: `ColorScheme.fromSeed` от акцента
/// палитры. Ручные цвета темы (заливка, подложка, ночные поверхности) при
/// этом терялись: в «Новом годе» основной `#904A44` вместо `#D8413B`, в
/// тёмной фон коричневый вместо тёмно-синего. Настройки получают схему от
/// профиля и красились так же.
void main() {
  test('схема профиля — схема темы приложения, а не своя из акцента', () {
    final src = File('lib/screens/profile_screen.dart').readAsStringSync();
    final start = src.indexOf('ColorScheme get _cs');
    expect(start, isNot(-1));
    final body = src.substring(start, src.indexOf(';', start));
    expect(body, contains('ProfileTheme.schemeFor('));
    expect(src, isNot(contains('ColorScheme.fromSeed(')));
  });

  test('у «Нового года» схема темы красная, а фон тёмной — ночной', () {
    final p = paletteFor(27, const []);
    final light = ProfileTheme.schemeFor(buildAppTheme(p, Brightness.light));
    final dark = ProfileTheme.schemeFor(buildAppTheme(p, Brightness.dark));
    expect(light.primary, const Color(0xFFD8413B));
    expect(dark.surface, const Color(0xFF16203A));
  });
}
