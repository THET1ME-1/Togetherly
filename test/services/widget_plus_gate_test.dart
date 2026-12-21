import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/widget_plus_gate.dart';

/// Платные виджеты были закрыты только в каталоге приложения. Из меню виджетов
/// самого телефона их ставил кто угодно: за 30 дней до 22.12.2026 заметками с
/// виджета пользовались 903 человека без Togetherly+ и 78 с ним.
void main() {
  const now = 1000000;
  Map<String, String>? verdict({bool purchased = false, bool confirmed = true, int trial = 0}) =>
      WidgetPlusGate.verdict(purchased: purchased, confirmed: confirmed, trialUntilMs: trial, nowMs: now);

  group('когда закрываем', () {
    test('сервер ответил «не куплено» — закрыто', () {
      expect(verdict(), {'plus_gate': 'locked', 'plus_gate_until': ''});
    });

    test('сервер не ответил — прежнее состояние не трогаем, заплативших не закрываем', () {
      expect(verdict(confirmed: false), isNull);
    });

    test('куплено — открыто и без подтверждения сервера', () {
      expect(verdict(purchased: true, confirmed: false), {'plus_gate': 'open', 'plus_gate_until': ''});
    });

    test('неделя из сундука — открыто до своего срока', () {
      expect(verdict(trial: now + 5000), {'plus_gate': 'trial', 'plus_gate_until': '${now + 5000}'});
      expect(verdict(trial: now - 1)!['plus_gate'], 'locked');
    });
  });

  group('замок стоит на каждом платном виджете', () {
    // Карточки каталога с `plus: true` — единственный список платного.
    final screen = File('lib/screens/widget_screen.dart').readAsStringSync();
    final note = RegExp(r"noteProviders = \[(.*?)\]").firstMatch(screen)![1]!;
    final providers = <String>{};
    final cards = <String>[];
    // Карточка — от своего `card('` до следующего.
    for (final part in screen.split(RegExp(r"\n +card\(\s*'")).skip(1)) {
      final id = part.substring(0, part.indexOf("'"));
      final body = part.split('\n    ];').first;
      if (!body.contains('plus: true')) continue;
      cards.add(id);
      final text = body.contains('noteProviders') ? note : body;
      providers.addAll(RegExp(r"'(\w+Provider)'").allMatches(text).map((x) => x[1]!));
    }

    test('список разобран: восемь карточек', () {
      expect(cards, hasLength(8));
      expect(providers, kPlusAndroidProviders.toSet());
    });

    test('Android: каждый рисуется только через замок', () {
      final sources = {
        for (final f in Directory('android/app/src/main/kotlin/com/togetherly/love').listSync().whereType<File>())
          if (f.path.endsWith('.kt')) f.path: f.readAsStringSync(),
      };
      for (final p in providers) {
        final parent = sources.values
            .map((s) => RegExp('class $p : (\\w+)\\(\\)').firstMatch(s)?[1])
            .firstWhere((x) => x != null, orElse: () => null);
        expect(parent, isNotNull, reason: 'нет класса $p');
        final file = sources.values.firstWhere((s) => s.contains('open class $parent'));
        expect(file, contains('open class $parent : PlusWidgetProvider('), reason: '$p рисуется мимо замка');
        expect(RegExp(r'(?<!fun )\brender\(').hasMatch(file), isFalse,
            reason: '$parent зовёт render() сам — надо show(), иначе замок обойдён');
      }
    });

    test('iPhone: каждый вид платных виджетов под замком, бесплатные — нет', () {
      final locked = <String>{};
      for (final f in Directory('ios/TogetherlyWidget').listSync().whereType<File>()) {
        if (!f.path.endsWith('.swift')) continue;
        final src = f.readAsStringSync();
        for (final m in RegExp(r'StaticConfiguration\(kind: "(\w+)".*?\n        \}\n', dotAll: true).allMatches(src)) {
          if (m[0]!.contains('.plusLocked(')) locked.add(m[1]!);
        }
      }
      expect(locked, kPlusIosKinds.toSet());
    });

    test('ключи одни и те же у приложения, Android и iPhone', () {
      for (final path in [
        'android/app/src/main/kotlin/com/togetherly/love/PlusWidgetProvider.kt',
        'ios/TogetherlyWidget/PlusLock.swift',
      ]) {
        final src = File(path).readAsStringSync();
        expect(src, contains('"${WidgetPlusGate.key}"'), reason: path);
        expect(src, contains('"${WidgetPlusGate.untilKey}"'), reason: path);
        expect(src, contains('loveapp://open/plus'), reason: path);
      }
    });
  });
}
