import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/giant_tree.dart';
import 'package:love_app/l10n/dict/moods.dart';
import 'package:love_app/l10n/uk/giant_tree.dart';
import 'package:love_app/l10n/uk/small_d.dart';
import 'package:love_app/l10n/zh/giant_tree.dart';
import 'package:love_app/l10n/zh/small_d.dart';
import 'package:love_app/models/giant_tree.dart';

/// Конверт «Одной ёлки» и названия семи эмоций — на всех девяти языках.
void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];

  test('каждая строка конверта есть на семи языках словаря', () {
    final gaps = [
      for (final e in giantTreeStrings.entries)
        for (final l in langs)
          if ((e.value[l] ?? '').trim().isEmpty) '${e.key}:$l',
    ];
    expect(gaps, isEmpty);
  });

  test('украинский и китайский покрывают все ключи и ничего лишнего', () {
    expect(giantTreeUk.keys.toSet(), giantTreeStrings.keys.toSet());
    expect(giantTreeZh.keys.toSet(), giantTreeStrings.keys.toSet());
  });

  test('имена пары не потерялись в письмах с именами', () {
    final lost = [
      for (final key in giantTreeStrings.keys.where((k) => k.endsWith('textNames'))) ...[
        for (final l in langs)
          if (!giantTreeStrings[key]![l]!.contains('{names}')) '$key:$l',
        if (!giantTreeUk[key]!.contains('{names}')) '$key:uk',
        if (!giantTreeZh[key]!.contains('{names}')) '$key:zh',
      ],
    ];
    expect(lost, isEmpty);
  });

  test('у каждой эмоции название на всех языках', () {
    final gaps = [
      for (final id in kGiantEmotions) ...[
        for (final l in langs)
          if ((moodsStrings['mood_$id']?[l] ?? '').trim().isEmpty) '$id:$l',
        if ((smallDUk['mood_$id'] ?? '').isEmpty) '$id:uk',
        if ((smallDZh['mood_$id'] ?? '').isEmpty) '$id:zh',
      ],
    ];
    expect(gaps, isEmpty);
  });
}
