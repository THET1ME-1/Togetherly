import '../utils/couple_days.dart';
import 'counter_pause.dart';
import 'pair_data.dart';
import 'timer_item.dart';

/// Начало отношений пары — одно на всё приложение.
///
/// `pair.startDate` — день, когда пара соединилась в приложении, а не начало
/// отношений. Брать его одно нельзя нигде: каждый раз, когда экран так делал,
/// люди видели «сегодняшнюю» годовщину или «3 дня вместе» при годах
/// отношений (обращения 24.08, 01.09, 22.10, 01.12, 03.12.2026). Дату считает
/// только [coupleStartDate] из таймера «Дней вместе», дня коннекта и
/// годовщины. Сторож — `test/models/couple_start_guard_test.dart`.
DateTime? pairStartOf(PairData pair, {TimerItem? systemTimer, DateTime? now}) =>
    coupleStartDate(
      timerStart: systemTimer?.startDate,
      groupStart: pair.startDate,
      anniversary: pair.anniversaryDate,
      now: now,
    );

/// Дата и число дней для счётчика, который человек мог поставить на свой
/// таймер («до отпуска», «с первой встречи»): свой таймер показывается как
/// есть, иначе — начало отношений общим правилом.
///
/// `start` — настоящая дата для подписей и годовщины. Кто считает от неё сам
/// (виджет, уведомление), берёт рядом `pauses`: дни паузы не прибавляются.
({DateTime? start, int days, CounterPauses pauses}) counterStart({
  TimerItem? chosen,
  TimerItem? systemTimer,
  DateTime? groupStart,
  DateTime? anniversary,
  DateTime? now,
}) {
  if (chosen != null && !chosen.isSystem) {
    final days = timerShownDays(chosen.startDate,
        countdown: chosen.isCountdown, now: now ?? DateTime.now());
    return (start: chosen.startDate, days: days.abs(), pauses: CounterPauses.none);
  }
  final pauses = (chosen ?? systemTimer)?.activePauses ?? CounterPauses.none;
  final start = coupleStartDate(
    timerStart: (chosen ?? systemTimer)?.startDate,
    groupStart: groupStart,
    anniversary: anniversary,
    now: now,
  );
  return (
    start: start,
    days: daysSinceStart(start, now ?? DateTime.now(), pauses: pauses),
    pauses: pauses,
  );
}
