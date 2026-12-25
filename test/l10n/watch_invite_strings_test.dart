import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/watch_invite.dart';
import 'package:love_app/l10n/uk/watch_invite.dart';
import 'package:love_app/l10n/zh/watch_invite.dart';

void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];

  test('каждая строка есть на девяти языках, имя не потеряно', () {
    expect(watchInviteUk.keys.toSet(), watchInviteStrings.keys.toSet());
    expect(watchInviteZh.keys.toSet(), watchInviteStrings.keys.toSet());
    watchInviteStrings.forEach((key, byLang) {
      final all = [for (final l in langs) byLang[l] ?? '', watchInviteUk[key]!, watchInviteZh[key]!];
      for (final text in all) {
        expect(text.trim(), isNotEmpty, reason: key);
        for (final slot in ['{name}', '{list}', '{title}']) {
          expect(text.contains(slot), byLang['ru']!.contains(slot), reason: '$key: $text');
        }
      }
    });
  });
}
