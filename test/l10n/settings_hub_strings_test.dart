import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/dict/settings_hub.dart';
import 'package:love_app/l10n/uk/settings_hub.dart';
import 'package:love_app/l10n/zh/settings_hub.dart';

/// Подписи разделов настроек говорят на всех девяти языках: пропавший
/// перевод показал бы английский посреди русского экрана.
void main() {
  const langs = ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de'];

  test('каждая строка есть на семи языках словаря', () {
    final gaps = [
      for (final e in settingsHubStrings.entries)
        for (final l in langs)
          if ((e.value[l] ?? '').trim().isEmpty) '${e.key}:$l',
    ];
    expect(gaps, isEmpty);
  });

  test('украинский и китайский покрывают все ключи и ничего лишнего', () {
    expect(settingsHubUk.keys.toSet(), settingsHubStrings.keys.toSet());
    expect(settingsHubZh.keys.toSet(), settingsHubStrings.keys.toSet());
  });
}
