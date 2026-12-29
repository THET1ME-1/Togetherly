import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/fair.dart';
import 'package:love_app/l10n/uk/fair.dart';
import 'package:love_app/l10n/zh/fair.dart';

void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];

  test('ярмарка на девяти языках, подстановки на месте', () {
    expect(fairUk.keys.toSet(), fairStrings.keys.toSet());
    expect(fairZh.keys.toSet(), fairStrings.keys.toSet());
    final mark = RegExp(r'\{\w+\}');
    Set<String?> marks(String s) => {for (final m in mark.allMatches(s)) m[0]};
    for (final e in fairStrings.entries) {
      for (final v in [for (final l in langs) e.value[l] ?? '', fairUk[e.key]!, fairZh[e.key]!]) {
        expect(v.trim(), isNotEmpty, reason: e.key);
        expect(marks(v), marks(e.value['ru']!), reason: e.key);
      }
    }
  });
}
