import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/timer_item.dart';
import 'package:love_app/utils/elapsed_parts.dart';

/// Отзыв в App Store 12.12.2026: «Дни меняются в 00, но часы при этом могут не
/// дойти до 24».
void main() {
  String show(DateTime from, DateTime to) {
    final p = elapsedParts(from, to);
    return '${p.years}-${p.months}-${p.days} ${p.hours}:${p.minutes}:${p.seconds}';
  }

  test('день прибавляется, когда часы дошли до 24, а не в полночь', () {
    final start = DateTime(2026, 9, 1, 20);
    expect(show(start, DateTime(2026, 9, 11, 23, 59)), '0-0-10 3:59:0');
    expect(show(start, DateTime(2026, 9, 12, 1)), '0-0-10 5:0:0');
    expect(show(start, DateTime(2026, 9, 12, 19, 59, 59)), '0-0-10 23:59:59');
    expect(show(start, DateTime(2026, 9, 12, 20)), '0-0-11 0:0:0');
  });

  test('за каждую минуту трёх месяцев счёт не идёт назад и не скачет', () {
    final start = DateTime(2026, 1, 31, 20, 30);
    var last = -1;
    for (var i = 0; i < 90 * 24 * 60; i += 7) {
      // Прибавляем настоящие минуты: в ночь перевода часов часа 03 не бывает.
      final p = elapsedParts(start, start.add(Duration(minutes: i)));
      final now = ((p.years * 12 + p.months) * 31 + p.days) * 86400 + p.hours * 3600 + p.minutes * 60;
      expect(p.days, inInclusiveRange(0, 30));
      // Конец короткого месяца занимает дни у февраля, там остаток стоит на нуле.
      if (p.days > 0) expect(now, greaterThanOrEqualTo(last), reason: 'минута $i');
      last = now;
    }
  });

  test('обратный отсчёт и нулевой промежуток', () {
    expect(show(DateTime(2026, 12, 1, 20), DateTime(2026, 12, 5, 19)), '0-0-3 23:0:0');
    expect(show(DateTime(2026, 12, 5), DateTime(2026, 12, 5)), '0-0-0 0:0:0');
    expect(show(DateTime(2026, 12, 6), DateTime(2026, 12, 5)), '0-0-0 0:0:0');
  });

  group('счёт отношений', () {
    TimerItem couple(DateTime start, {bool system = true}) =>
        TimerItem(id: 't', title: '♥', startDate: start, isSystem: system);
    final start = DateTime(2026, 9, 1, 20);

    test('идёт от начала дня: круг и «N дней вместе» меняются разом', () {
      for (final now in [DateTime(2026, 9, 12), DateTime(2026, 9, 12, 1), DateTime(2026, 9, 12, 23, 59)]) {
        final p = elapsedParts(couple(start).dialStart(now), now);
        expect(p.days, timerShownDays(start, countdown: false, now: now), reason: '$now');
        expect(p.hours, now.hour);
      }
    });

    test('в годовщину круг с утра показывает год', () {
      final p = elapsedParts(couple(start).dialStart(DateTime(2027, 9, 1, 8)), DateTime(2027, 9, 1, 8));
      expect((p.years, p.months, p.days), (1, 0, 0));
    });

    test('в первый день часы — настоящие', () {
      final now = DateTime(2026, 9, 1, 21);
      expect(elapsedParts(couple(start).dialStart(now), now).hours, 1);
    });

    test('свой таймер со временем идёт от своей минуты', () {
      expect(couple(start, system: false).dialStart(DateTime(2026, 9, 12)), start);
    });
  });
}
