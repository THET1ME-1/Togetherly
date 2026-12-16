import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/ailment_multi.dart';
import 'package:love_app/l10n/uk/ailment_multi.dart';
import 'package:love_app/l10n/zh/ailment_multi.dart';

/// Строки нескольких состояний самочувствия есть на всех девяти языках, и
/// метка имени `{name}` не потерялась ни в одном заголовке.
void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];
  const withName = ['ail.titleF', 'ail.titleM', 'ail.titleX'];

  test('каждая строка есть на семи языках словаря', () {
    final gaps = [
      for (final e in ailmentMultiStrings.entries)
        for (final l in langs)
          if ((e.value[l] ?? '').trim().isEmpty) '${e.key}:$l',
    ];
    expect(gaps, isEmpty);
  });

  test('украинский и китайский покрывают все ключи и ничего лишнего', () {
    expect(ailmentMultiUk.keys.toSet(), ailmentMultiStrings.keys.toSet());
    expect(ailmentMultiZh.keys.toSet(), ailmentMultiStrings.keys.toSet());
  });

  test('метка имени на месте во всех языках', () {
    final lost = [
      for (final key in withName) ...[
        for (final l in langs)
          if (!ailmentMultiStrings[key]![l]!.contains('{name}')) '$key:$l',
        if (!ailmentMultiUk[key]!.contains('{name}')) '$key:uk',
        if (!ailmentMultiZh[key]!.contains('{name}')) '$key:zh',
      ],
    ];
    expect(lost, isEmpty);
  });
}
