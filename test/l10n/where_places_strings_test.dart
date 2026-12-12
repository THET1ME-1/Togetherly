import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/where_places.dart';
import 'package:love_app/l10n/uk/where_places.dart';
import 'package:love_app/l10n/where_places_text.dart';
import 'package:love_app/l10n/zh/where_places.dart';

/// Строки «Где мы» + наши места на всех девяти языках, метки `{…}` на месте,
/// формы чисел.
void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];

  test('каждая строка есть на семи языках словаря', () {
    final gaps = [
      for (final e in wherePlacesStrings.entries)
        for (final l in langs)
          if ((e.value[l] ?? '').trim().isEmpty) '${e.key}:$l',
    ];
    expect(gaps, isEmpty);
  });

  test('украинский и китайский покрывают все ключи и ничего лишнего', () {
    expect(wherePlacesUk.keys.toSet(), wherePlacesStrings.keys.toSet());
    expect(wherePlacesZh.keys.toSet(), wherePlacesStrings.keys.toSet());
  });

  test('метки во всех переводах те же, что в русском', () {
    final mark = RegExp(r'\{[a-z]+\}');
    final lost = <String>[];
    for (final e in wherePlacesStrings.entries) {
      final want = mark.allMatches(e.value['ru']!).map((m) => m[0]).toSet();
      for (final l in langs) {
        final got = mark.allMatches(e.value[l]!).map((m) => m[0]).toSet();
        if (!got.containsAll(want)) lost.add('${e.key}:$l');
      }
      for (final (l, map) in [('uk', wherePlacesUk), ('zh', wherePlacesZh)]) {
        final got = mark.allMatches(map[e.key]!).map((m) => m[0]).toSet();
        if (!got.containsAll(want)) lost.add('${e.key}:$l');
      }
    }
    expect(lost, isEmpty);
  });

  test('формы чисел', () {
    expect([1, 2, 5, 11, 12, 21, 22, 25, 111].map((n) => wpForm('ru', n)).toList(),
        ['One', 'Few', 'Many', 'Many', 'Many', 'One', 'Few', 'Many', 'Many']);
    expect(wpForm('en', 1), 'One');
    expect(wpForm('en', 0), 'Many');
    expect(wpForm('fr', 0), 'One');
  });
}
