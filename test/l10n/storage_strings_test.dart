import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/storage.dart';
import 'package:love_app/l10n/uk/storage.dart';
import 'package:love_app/l10n/zh/storage.dart';

/// Строки пункта «Память телефона» есть на всех девяти языках, и метка
/// размера `{size}` не потерялась ни в одном переводе.
void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];
  const withSize = ['mem.used', 'mem.confirm', 'mem.freed'];

  test('каждая строка есть на семи языках словаря', () {
    final gaps = [
      for (final e in storageStrings.entries)
        for (final l in langs)
          if ((e.value[l] ?? '').trim().isEmpty) '${e.key}:$l',
    ];
    expect(gaps, isEmpty);
  });

  test('украинский и китайский покрывают все ключи и ничего лишнего', () {
    expect(storageUk.keys.toSet(), storageStrings.keys.toSet());
    expect(storageZh.keys.toSet(), storageStrings.keys.toSet());
  });

  test('метка размера на месте во всех языках', () {
    final lost = [
      for (final key in withSize) ...[
        for (final l in langs)
          if (!storageStrings[key]![l]!.contains('{size}')) '$key:$l',
        if (!storageUk[key]!.contains('{size}')) '$key:uk',
        if (!storageZh[key]!.contains('{size}')) '$key:zh',
      ],
    ];
    expect(lost, isEmpty);
  });
}
