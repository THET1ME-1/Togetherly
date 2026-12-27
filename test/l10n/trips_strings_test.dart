import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/trips.dart';
import 'package:love_app/l10n/uk/trips.dart';
import 'package:love_app/l10n/zh/trips.dart';

/// Строки журнала поездок на всех девяти языках, метки `{…}` на месте.
void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];

  test('каждая строка есть на семи языках словаря', () {
    final gaps = [
      for (final e in tripsStrings.entries)
        for (final l in langs)
          if ((e.value[l] ?? '').trim().isEmpty) '${e.key}:$l',
    ];
    expect(gaps, isEmpty);
  });

  test('украинский и китайский покрывают все ключи и ничего лишнего', () {
    expect(tripsUk.keys.toSet(), tripsStrings.keys.toSet());
    expect(tripsZh.keys.toSet(), tripsStrings.keys.toSet());
  });

  test('метки во всех переводах те же, что в русском', () {
    final mark = RegExp(r'\{[a-z]+\}');
    final lost = <String>[];
    for (final e in tripsStrings.entries) {
      final want = mark.allMatches(e.value['ru']!).map((m) => m[0]).toSet();
      for (final l in langs) {
        final got = mark.allMatches(e.value[l]!).map((m) => m[0]).toSet();
        if (!got.containsAll(want)) lost.add('${e.key}:$l');
      }
      for (final (l, map) in [('uk', tripsUk), ('zh', tripsZh)]) {
        final got = mark.allMatches(map[e.key]!).map((m) => m[0]).toSet();
        if (!got.containsAll(want)) lost.add('${e.key}:$l');
      }
    }
    expect(lost, isEmpty);
  });
}
