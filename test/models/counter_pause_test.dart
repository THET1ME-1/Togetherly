import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/counter_pause.dart';
import 'package:love_app/models/couple_start.dart';
import 'package:love_app/models/days_together_plan.dart';
import 'package:love_app/models/timer_item.dart';
import 'package:love_app/models/year_progress.dart';
import 'package:love_app/utils/couple_days.dart';

/// Счёт отношений на паузе (26.12.2026): дни паузы не прибавляются, дата
/// начала и годовщина остаются на месте.
void main() {
  final start = DateTime(2026, 5, 27, 15, 30); // 26 декабря — 213 дней
  DateTime d(int y, int m, int day, [int h = 12]) => DateTime(y, m, day, h);

  int days(CounterPauses p, DateTime now) =>
      coupleDaysTogether(timerStart: start, pauses: p, now: now)!;

  final open = CounterPauses.none.pauseFrom(d(2026, 12, 26));
  final closed = open.resumeOn(d(2027, 1, 5));

  test('без паузы счёт прежний', () {
    expect(days(CounterPauses.none, d(2026, 12, 26)), 213);
  });

  test('на паузе число стоит, до неё — как было', () {
    expect(days(open, d(2026, 12, 25)), 212);
    expect(days(open, d(2026, 12, 26)), 213);
    expect(days(open, d(2026, 12, 27, 0)), 213);
    expect(days(open, d(2027, 3, 1)), 213);
    expect(open.isPaused, isTrue);
  });

  test('после «Продолжить» счёт идёт дальше с того же числа', () {
    expect(closed.isPaused, isFalse);
    expect(days(closed, d(2027, 1, 5)), 213);
    expect(days(closed, d(2027, 1, 6)), 214);
  });

  test('пауза прошедшим днём возвращает число того дня', () {
    expect(days(CounterPauses.none.pauseFrom(d(2026, 12, 19)), d(2026, 12, 26)), 206);
  });

  test('вторая пауза складывается с первой', () {
    final two = closed.pauseFrom(d(2027, 1, 10));
    expect(days(two, d(2027, 1, 20)), 218);
    expect(two.resumeOn(d(2027, 1, 20)).list, hasLength(2));
  });

  test('удалённая пауза возвращает дни', () {
    expect(days(closed.without(closed.list.first), d(2027, 1, 6)), 224);
    expect(open.without(open.list.last).isPaused, isFalse);
  });

  test('продолжили в тот же день — паузы не было', () {
    expect(open.resumeOn(d(2026, 12, 26)).list, isEmpty);
  });

  test('новую паузу раньше конца прошлой не поставить', () {
    expect(closed.earliest(start), DateTime(2027, 1, 5));
    expect(CounterPauses.none.earliest(start), DateTime(2026, 5, 27));
    expect(closed.pauseFrom(d(2026, 12, 30)).list.last.from, DateTime(2027, 1, 5));
  });

  test('начало сдвинули позже паузы — она не отнимает лишнего', () {
    expect(coupleDaysTogether(timerStart: d(2027, 1, 3), pauses: closed, now: d(2027, 1, 6)), 1);
    expect(coupleDaysTogether(timerStart: d(2027, 2, 1), pauses: closed, now: d(2027, 2, 6)), 5);
  });

  test('запись переживает поездку на сервер, мусор не роняет', () {
    final back = CounterPauses.fromJson(closed.toJson());
    expect(back.toJson(), [
      {'from': '2026-12-26', 'to': '2027-01-05'},
    ]);
    expect(CounterPauses.fromJson(open.toJson()).isPaused, isTrue);
    expect(CounterPauses.fromJson(null).list, isEmpty);
    expect(CounterPauses.fromJson([1, {'from': 'x'}, {'to': '2026-01-01'}]).list, isEmpty);
    // Конец раньше начала — не пауза.
    expect(CounterPauses.fromJson([{'from': '2026-12-26', 'to': '2026-12-01'}]).list, isEmpty);
  });

  test('виджет: сдвинутое начало и день остановки дают то же число', () {
    int native(CounterPauses p, DateTime now) {
      final frozen = p.frozenAt(start, now);
      return calendarDaysBetween(p.countStart(start), frozen ?? now);
    }

    for (final p in [CounterPauses.none, open, closed, closed.pauseFrom(d(2027, 1, 10))]) {
      for (var i = 0; i < 60; i++) {
        final now = d(2026, 12, 26 + i);
        if (p.list.any((e) => e.from.isAfter(now) || (e.to?.isAfter(now) ?? false))) continue;
        expect(native(p, now), days(p, now), reason: '$now');
      }
    }
  });

  test('таймер отношений считает с паузой, свой и обратный — без неё', () {
    TimerItem t({bool system = true, bool countdown = false}) => TimerItem(
        id: 't', title: 't', startDate: start, isSystem: system, isCountdown: countdown, pauses: closed);
    final c = counterStart(chosen: t(), systemTimer: t(), now: d(2027, 1, 6));
    expect(c.days, 214);
    expect(c.start, start, reason: 'дата начала не сдвигается');
    expect(c.pauses.list, hasLength(1));
    final own = counterStart(chosen: t(system: false), systemTimer: t(), now: d(2027, 1, 6));
    expect(own.days, 224);
    expect(own.pauses.list, isEmpty);
    expect(TimerItem.fromJson(t().toJson()).pauses.toJson(), closed.toJson());
    // Свежая сборка всегда шлёт поле: по его отсутствию сервер узнаёт старую
    // и паузу не теряет.
    expect(TimerItem(id: 's', title: '', startDate: start, isSystem: true).toJson()['pauses'], isEmpty);
    expect(t(system: false).toJson().containsKey('pauses'), isFalse);
    expect(t().copyWith(title: 'x').pauses.list, hasLength(1));
  });

  test('кольцо года: дни с паузой, годовщина в свою дату', () {
    final y = YearProgress.between(start, d(2027, 1, 6), pauses: closed);
    expect(y.daysTotal, 214);
    expect(y.nextAnniversary, DateTime(2027, 5, 27));
    expect(y.daysToNextAnniversary, 141);
  });

  test('уведомления по дням идут тем же счётом', () {
    final t = daysTogetherTicks(start: start, from: d(2027, 1, 5), count: 2, pauses: closed);
    expect([for (final e in t) e.days], [214, 215]);
  });
}
