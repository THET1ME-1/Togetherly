import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/timer_item.dart';

/// Редактор таймера показывает то же число, что главная и профиль
/// (01.12.2026, «почему разное количество дней показывает, хотя всего один
/// таймер»): таймер с 02.07.2026 22:25, ночь на 1 декабря — профиль 152,
/// предпросмотр в редакторе 151.
void main() {
  final start = DateTime(2026, 7, 2, 22, 25);

  test('счёт вперёд — клетками календаря, ночью день не теряется', () {
    expect(timerShownDays(start, countdown: false, now: DateTime(2026, 12, 1, 2, 6)), 152);
    expect(timerShownDays(start, countdown: false, now: DateTime(2026, 12, 1, 23, 0)), 152);
  });

  test('обратный отсчёт — сутками, как рядом тикающие часы', () {
    final meet = DateTime(2026, 12, 5, 19, 0);
    expect(timerShownDays(meet, countdown: true, now: DateTime(2026, 12, 1, 20, 0)), 3);
    expect(timerShownDays(meet, countdown: true, now: DateTime(2026, 12, 1, 18, 0)), 4);
  });

  test('редактор и карточка таймера совпадают', () {
    final t = TimerItem(id: 't', title: '♥', startDate: DateTime.now().subtract(const Duration(days: 151, hours: 20)));
    expect(timerShownDays(t.startDate, countdown: false, now: DateTime.now()), t.daysElapsed);
  });
}
