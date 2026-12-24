import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/fortune.dart';
import 'package:love_app/l10n/uk/fortune.dart';
import 'package:love_app/l10n/zh/fortune.dart';
import 'package:love_app/services/fortune_service.dart';

/// «Гадание» вне своей страницы — на всех девяти языках, и страница узнаёт
/// язык приложения (24.12.2026: раньше режим открывался только по-русски).
void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];

  test('каждая строка есть на семи языках словаря', () {
    final gaps = [
      for (final e in fortuneStrings.entries)
        for (final l in langs)
          if ((e.value[l] ?? '').trim().isEmpty) '${e.key}:$l',
    ];
    expect(gaps, isEmpty);
  });

  test('украинский и китайский покрывают все ключи и ничего лишнего', () {
    expect(fortuneUk.keys.toSet(), fortuneStrings.keys.toSet());
    expect(fortuneZh.keys.toSet(), fortuneStrings.keys.toSet());
  });

  test('имя партнёра не потерялось, русские буквы не остались', () {
    const key = 'ft.waitsNamed';
    for (final v in [...fortuneStrings[key]!.values, fortuneUk[key]!, fortuneZh[key]!]) {
      expect(v, contains('{name}'));
    }
    final cyr = RegExp('[А-Яа-яЁё]');
    expect([
      for (final e in fortuneStrings.entries)
        for (final l in langs.skip(1))
          if (cyr.hasMatch(e.value[l]!)) '${e.key}:$l',
      for (final e in fortuneZh.entries)
        if (cyr.hasMatch(e.value)) '${e.key}:zh',
    ], isEmpty);
  });

  test('страница получает язык приложения', () {
    expect(FortuneService.pageUrl('v0123456789ab'), isNot(contains('lang=')));
    expect(FortuneService.pageUrl('v0123456789ab', lang: 'de'), contains('&lang=de'));
  });
}
