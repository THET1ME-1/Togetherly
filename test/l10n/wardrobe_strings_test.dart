import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/de/inline.dart';
import 'package:love_app/l10n/es/inline.dart';
import 'package:love_app/l10n/fr/inline.dart';
import 'package:love_app/l10n/it/inline.dart';
import 'package:love_app/l10n/pt/inline.dart';
import 'package:love_app/l10n/uk/inline.dart';
import 'package:love_app/l10n/uk/wardrobe.dart';
import 'package:love_app/l10n/zh/inline.dart';
import 'package:love_app/l10n/zh/wardrobe.dart';

/// Гардероб Ту переведён на все языки. До 28.12.2026 украинцы и китайцы
/// видели экран и названия вещей по-английски.
void main() {
  const tables = {
    'uk': kUkByEnglish,
    'zh': kZhByEnglish,
    'pt': kPtByEnglish,
    'it': kItByEnglish,
    'es': kEsByEnglish,
    'fr': kFrByEnglish,
    'de': kDeByEnglish,
  };

  test('строки экрана и названия вещей есть в каждой таблице', () {
    expect(kUkWardrobe.keys.toSet(), kZhWardrobe.keys.toSet());
    for (final MapEntry(key: lang, value: table) in tables.entries) {
      final missing = [for (final k in kUkWardrobe.keys) if (!table.containsKey(k)) k];
      expect(missing, isEmpty, reason: lang);
    }
  });

  test('новая строка на экране гардероба не остаётся без перевода', () {
    final src = File('lib/screens/tu_wardrobe_screen.dart').readAsStringSync();
    final english = RegExp(r"ruEn\(\s*'[^']*'\s*,\s*'([^']*)'").allMatches(src).map((m) => m[1]!);
    expect(english.length, greaterThan(20));
    for (final line in english) {
      var n = 0;
      final shape = line.startsWith('“{0}”') ? line : line.replaceAllMapped(RegExp(r'\$\{[^}]*\}|\$\w+'), (_) => '{${n++}}');
      expect(kUkByEnglish, contains(shape));
    }
  });
}
