import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/pair_time.dart';
import 'package:love_app/services/app_zone.dart';
import 'package:love_app/services/device_time_zone.dart';
import 'package:love_app/utils/pair_time.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Часовой пояс в настройках приложения (12.12.2026). Владелец: «менять не в
/// настройках телефона, а в настройках приложения». Выбранный пояс — это «моё
/// время» для пары: что видит партнёр, моё время в «Нашем времени» и
/// напоминания по моим часам. Пусто — как на телефоне.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppZone.instance.load();
    await AppZone.instance.set(null);
  });

  test('без выбора — пояс телефона', () {
    final now = DateTime(2026, 12, 12, 12);
    expect(AppZone.instance.zoneNow(now), PairTime.zoneNow(now));
  });

  test('выбранный пояс даёт своё смещение, с переходом на летнее время', () async {
    await AppZone.instance.set('America/New_York');
    expect(AppZone.instance.zoneNow(DateTime.utc(2026, 1, 15, 12)), '-05:00');
    expect(AppZone.instance.zoneNow(DateTime.utc(2026, 7, 15, 12)), '-04:00');
  });

  test('выбор переживает перезапуск', () async {
    await AppZone.instance.set('Asia/Tokyo');
    await AppZone.instance.load();
    expect(AppZone.instance.name.value, 'Asia/Tokyo');
  });

  test('неизвестное имя не принимается', () async {
    await AppZone.instance.set('Mars/Olympus');
    expect(AppZone.instance.name.value, isNull);
  });

  test('имя пояса для сервера — выбранное', () async {
    await AppZone.instance.set('Europe/Moscow');
    expect(await deviceTimeZone(), 'Europe/Moscow');
  });

  test('«Наше время» считает моё время по выбранному поясу', () async {
    await AppZone.instance.set('Asia/Tokyo');
    final now = DateTime.utc(2026, 12, 12, 10);
    // Партнёр в Москве (+3), я «в Токио» (+9): у партнёра на 6 часов раньше.
    final t = pairTimeOf('+03:00', now: now)!;
    expect(t.mine.hour, 19);
    expect(t.theirs.hour, 13);
    expect(t.diff, const Duration(hours: -6));
  });

  test('тот же пояс, что у партнёра, — часов нет', () async {
    await AppZone.instance.set('Asia/Tokyo');
    expect(pairTimeOf('+09:00', now: DateTime.utc(2026, 12, 12, 10)), isNull);
  });

  test('список поясов: города, без служебных Etc', () {
    final zones = AppZone.zones();
    expect(zones, contains('Europe/Chisinau'));
    expect(zones, contains('Europe/Moscow'));
    expect(zones.where((z) => z.startsWith('Etc/')), isEmpty);
  });

  test('поиск находит по-русски и по-английски', () {
    expect(AppZone.search('москва', 'ru'), contains('Europe/Moscow'));
    expect(AppZone.search('new york', 'ru'), contains('America/New_York'));
    expect(AppZone.search('кишин', 'ru'), contains('Europe/Chisinau'));
  });

  test('подпись города: русское имя, где оно есть', () {
    expect(AppZone.cityName('Europe/Moscow', 'ru'), 'Москва');
    expect(AppZone.cityName('America/New_York', 'en'), 'New York');
  });
}
