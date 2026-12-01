import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/newcomer.dart';
import 'package:love_app/services/ui_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Подсказки — только новым аккаунтам (01.12.2026, владелец: «бесят
/// подсказки… включение каждый раз после переустановки, только для новых
/// пользователей оставить»). Отметки «показано» живут на телефоне, и после
/// переустановки давний аккаунт проходил все подсказки заново.
void main() {
  final now = DateTime.utc(2026, 12, 1, 12);

  group('кто новичок', () {
    test('неделя с регистрации — новичок, дальше нет', () {
      expect(isNewcomer(now.subtract(const Duration(days: 6, hours: 23)), now), isTrue);
      expect(isNewcomer(now.subtract(const Duration(days: 7, hours: 1)), now), isFalse);
    });
    test('до входа (приветствие, регистрация) — новичок', () {
      expect(isNewcomer(null, now), isTrue);
    });
  });

  group('подсказки', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    tearDown(() => Newcomer.debugCreated = null);

    test('давний аккаунт после переустановки: подсказка считается показанной', () async {
      Newcomer.debugCreated = () => DateTime.now().subtract(const Duration(days: 90));
      expect(await UiPrefs.hintSeen('nav_tour'), isTrue);
    });
    test('новый аккаунт: подсказка ждёт показа, после показа — нет', () async {
      Newcomer.debugCreated = () => DateTime.now().subtract(const Duration(hours: 2));
      expect(await UiPrefs.hintSeen('nav_tour'), isFalse);
      await UiPrefs.markHintSeen('nav_tour');
      expect(await UiPrefs.hintSeen('nav_tour'), isTrue);
    });
  });
}
