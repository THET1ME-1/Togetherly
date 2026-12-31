import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/pair_story.dart';
import 'package:love_app/l10n/uk/pair_story.dart';
import 'package:love_app/l10n/zh/pair_story.dart';

void main() {
  test('слова историй есть на девяти языках', () {
    const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];
    expect([
      for (final e in pairStoryStrings.entries)
        for (final l in langs)
          if ((e.value[l] ?? '').trim().isEmpty) '${e.key}:$l',
    ], isEmpty);
    expect(pairStoryUk.keys.toSet(), pairStoryStrings.keys.toSet());
    expect(pairStoryZh.keys.toSet(), pairStoryStrings.keys.toSet());
  });
}
