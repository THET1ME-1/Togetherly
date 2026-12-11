import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/gift_shelf.dart';
import 'package:love_app/l10n/uk/gift_shelf.dart';
import 'package:love_app/l10n/zh/gift_shelf.dart';

/// Строки «убрать подарок с полки» есть на всех девяти языках, и метка числа
/// `{count}` не потерялась ни в одном переводе.
void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];
  const withCount = [
    'gs.confirmAllBody',
    'gs.hiddenButton',
    'gs.removedMany',
    'gs.countTotal',
    'gs.countAction',
  ];

  test('каждая строка есть на семи языках словаря', () {
    final gaps = [
      for (final e in giftShelfStrings.entries)
        for (final l in langs)
          if ((e.value[l] ?? '').trim().isEmpty) '${e.key}:$l',
    ];
    expect(gaps, isEmpty);
  });

  test('украинский и китайский покрывают все ключи и ничего лишнего', () {
    expect(giftShelfUk.keys.toSet(), giftShelfStrings.keys.toSet());
    expect(giftShelfZh.keys.toSet(), giftShelfStrings.keys.toSet());
  });

  test('метка числа на месте во всех языках', () {
    final lost = [
      for (final key in withCount) ...[
        for (final l in langs)
          if (!giftShelfStrings[key]![l]!.contains('{count}')) '$key:$l',
        if (!giftShelfUk[key]!.contains('{count}')) '$key:uk',
        if (!giftShelfZh[key]!.contains('{count}')) '$key:zh',
      ],
    ];
    expect(lost, isEmpty);
  });
}
