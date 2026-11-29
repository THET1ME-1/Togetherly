import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/user_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Сезонная тема у человека: дата регистрации живёт на телефоне, а тема,
/// которую человек не застал, не красит приложение, даже если номер её
/// как-то оказался в настройках (перенос с другого устройства, старая копия).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => UserData.clock = DateTime.now);

  test('дата регистрации поднимается с телефона', () async {
    final registered = DateTime.utc(2026, 10, 30, 9);
    SharedPreferences.setMockInitialValues({
      'registeredAt': registered.millisecondsSinceEpoch,
    });
    final data = UserData();
    await data.loadFromPrefs();
    expect(data.registeredAt, registered);
  });

  test('не застал Хэллоуин — приложение в теме по умолчанию', () async {
    UserData.clock = () => DateTime.utc(2026, 11, 20);
    SharedPreferences.setMockInitialValues({
      'themeId': 25,
      'registeredAt': DateTime.utc(2026, 11, 3).millisecondsSinceEpoch,
    });
    final data = UserData();
    await data.loadFromPrefs();
    expect(data.themeId, 0);
    expect(data.hasTheme(25), isFalse);
  });

  // Новый год остаётся у тех, кто заходил в декабре: отметку `ny2026` ставит
  // сервер в `users.season_keep`, телефон держит её в prefs.
  group('новогодняя тема по отметке «заходил в декабре»', () {
    final march = DateTime.utc(2027, 3, 1);
    final longAgo = DateTime.utc(2025, 5, 1).millisecondsSinceEpoch;

    test('с отметкой тема остаётся', () async {
      UserData.clock = () => march;
      SharedPreferences.setMockInitialValues({'themeId': 27, 'registeredAt': longAgo, 'season_keep': 'ny2026'});
      final data = UserData();
      await data.loadFromPrefs();
      expect(data.seasonMarks, {'ny2026'});
      expect(data.themeId, 27);
      expect(data.hasTheme(27), isTrue);
    });

    test('без отметки — нет, даже у давнего', () async {
      UserData.clock = () => march;
      SharedPreferences.setMockInitialValues({'themeId': 27, 'registeredAt': longAgo, 'season_keep': ''});
      final data = UserData();
      await data.loadFromPrefs();
      expect(data.themeId, 0);
      expect(data.hasTheme(27), isFalse);
    });
  });

  test('отметки из профиля: строка через запятую, пусто и нет поля', () {
    expect(UserData.parseSeasonMarks('ny2026, hw2026'), {'ny2026', 'hw2026'});
    expect(UserData.parseSeasonMarks(''), <String>{});
    expect(UserData.parseSeasonMarks(null), isNull);
  });

  test('застал — тема остаётся и после праздника', () async {
    UserData.clock = () => DateTime.utc(2026, 11, 20);
    SharedPreferences.setMockInitialValues({
      'themeId': 25,
      'registeredAt': DateTime.utc(2026, 10, 2).millisecondsSinceEpoch,
    });
    final data = UserData();
    await data.loadFromPrefs();
    expect(data.themeId, 25);
    expect(data.hasTheme(25), isTrue);
  });
}
