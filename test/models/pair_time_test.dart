import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/pair_time.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «Наше время» (12.12.2026): карточка с часами пары выезжает из-под
/// аватарок, когда пояса разные.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocaleService.instance.setLanguage(AppLanguage.ru);
  });

  String zoneOf(Duration d) {
    final m = d.abs().inMinutes;
    return '${d.isNegative ? '-' : '+'}${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  }

  test('время суток: утро 5–11, день 12–17, вечер 18–22, ночь 23–4', () {
    expect(dayPartOf(5), DayPart.morning);
    expect(dayPartOf(11), DayPart.morning);
    expect(dayPartOf(12), DayPart.day);
    expect(dayPartOf(17), DayPart.day);
    expect(dayPartOf(18), DayPart.evening);
    expect(dayPartOf(22), DayPart.evening);
    expect(dayPartOf(23), DayPart.night);
    expect(dayPartOf(0), DayPart.night);
    expect(dayPartOf(4), DayPart.night);
  });

  test('пояса разные — время партнёра и разница', () {
    final now = DateTime.now();
    final t = pairTimeOf(zoneOf(now.timeZoneOffset + const Duration(hours: 4)), now: now)!;
    expect(t.diff, const Duration(hours: 4));
    expect(t.theirs.difference(t.mine), const Duration(hours: 4));
  });

  test('пояс один, пусто или мусор — карточки нет', () {
    final now = DateTime.now();
    expect(pairTimeOf(zoneOf(now.timeZoneOffset), now: now), isNull);
    expect(pairTimeOf(null, now: now), isNull);
    expect(pairTimeOf('завтра', now: now), isNull);
  });

  test('разница словами: позже, раньше, с минутами, имя без падежа', () {
    expect(pairTimeDiffText(const Duration(hours: 4), 'Аня'), 'Аня: на 4 ч позже');
    expect(pairTimeDiffText(const Duration(hours: -3), 'Аня'), 'Аня: на 3 ч раньше');
    expect(pairTimeDiffText(const Duration(hours: 5, minutes: 30), 'Аня'), 'Аня: на 5 ч 30 мин позже');
    expect(pairTimeDiffText(const Duration(minutes: -45), 'Аня'), 'Аня: на 45 мин раньше');
  });
}
