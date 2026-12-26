import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/counter_pause.dart';
import 'package:love_app/l10n/uk/counter_pause.dart';
import 'package:love_app/l10n/zh/counter_pause.dart';

/// Строки паузы есть на девяти языках, метка даты не потерялась.
void main() {
  test('полнота и метка', () {
    for (final e in counterPauseStrings.entries) {
      for (final l in ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de']) {
        expect((e.value[l] ?? '').trim(), isNotEmpty, reason: '${e.key}:$l');
      }
    }
    expect(counterPauseUk.keys.toSet(), counterPauseStrings.keys.toSet());
    expect(counterPauseZh.keys.toSet(), counterPauseStrings.keys.toSet());
    for (final t in [...counterPauseStrings['cp.since']!.values, counterPauseUk['cp.since']!, counterPauseZh['cp.since']!]) {
      expect(t, contains('{date}'));
    }
  });
}
