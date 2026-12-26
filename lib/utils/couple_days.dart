/// Единый расчёт срока отношений — «вместе N дней».
///
/// Дат три, и они почти всегда разные:
///  * `group.start_date` — момент КОННЕКТА (когда пара сошлась в приложении);
///  * дата системного таймера «Дней вместе» — начало отношений, её человек
///    правит колесом на главной;
///  * годовщина из профиля — та самая «дата знакомства», которую люди вводят
///    первой, потому что поле лежит на виду.
///
/// Профили считали срок от даты коннекта, а главный экран — от таймера, и одна
/// пара видела «53 дня» в профиле против «73» на главной. Годовщину не считал
/// никто: пара, сошедшаяся в приложении вчера, видела «0 дней» при годовщине
/// годовой давности (жалоба @qwinken, 24.08.2026). Берём САМУЮ РАННЮЮ из трёх:
/// отношения не короче ни коннекта, ни таймера, ни годовщины. Та же формула
/// работает в достижениях (`AchievementService`).
library;

import '../models/counter_pause.dart';

/// Настоящая дата начала отношений.
///
/// Порядок такой:
///  1. человек правил системный таймер — его дата и есть начало, ни коннект,
///     ни годовщина в расчёт не идут: свой срок он уже выставил;
///  2. таймер стоит нетронутым — пустоту закрывает годовщина, если она раньше.
///
/// До 12.10.2026 в первом случае бралась более ранняя из таймера и коннекта.
/// Это ломало пары, которые сошлись в приложении РАНЬШЕ, чем начали
/// встречаться: коннект 25 августа, свою дату выставили на 14 сентября — и
/// виджет «Дней вместе» с профилем показывали 46 дней от коннекта рядом с 26
/// днями на главной (обращение из приёмной). На проде таймер стоял позже
/// коннекта у 614 живых пар. День коннекта значит лишь, когда поставили
/// приложение, и названную человеком дату перебивать не должен.
///
/// Таймер в будущем началом не считается (год набрали с ошибкой): пока дата
/// впереди, считаем от коннекта, иначе счёт стоял бы на нуле.
///
/// «Правил» видно по дню: у нетронутого таймера дата равна дню коннекта, её
/// ставит само приложение при создании пары. На проде так у 13 377 пар, ещё
/// 29 962 отодвинули таймер назад и 452 — вперёд. Годовщину вводят 15 903, и у
/// 3 370 из них таймер как раз нетронут — это и есть «вместе 0 дней» при
/// годовщине годовой давности. Слепая «самая ранняя из трёх» отняла бы
/// выставленный срок у 1 605 пар, где годовщина стоит раньше правленого
/// таймера.
///
/// null — ни одной даты нет.
DateTime? coupleStartDate({
  DateTime? timerStart,
  DateTime? groupStart,
  DateTime? anniversary,
  DateTime? now,
}) {
  final edited = timerStart != null &&
      (groupStart == null || !_sameDay(timerStart, groupStart));
  if (edited && !_dayOf(timerStart).isAfter(_dayOf(now ?? DateTime.now()))) {
    return timerStart;
  }
  final dates = edited
      ? [timerStart, groupStart]
      : [timerStart, groupStart, anniversary];
  DateTime? earliest;
  for (final d in dates) {
    if (d == null) continue;
    if (earliest == null || d.isBefore(earliest)) earliest = d;
  }
  return earliest;
}

/// Сколько клеток календаря от дня [from] до дня [to]; час обоих отброшен.
///
/// Так считает главный экран (`TimerItem.daysElapsed`), кольцо года и натив
/// виджетов (`YearMath.kt`, `daysSince` в Swift). Полные сутки от часа начала
/// (`difference().inDays`) ночью давали на день меньше: пара, начавшая в три
/// часа дня, до трёх часов видела вчерашнее число. Часы делятся на 24 с
/// округлением, потому что сутки перевода на летнее время короче или длиннее
/// 24 часов, и деление нацело съедало бы день.
int calendarDaysBetween(DateTime from, DateTime to) {
  final a = DateTime(from.year, from.month, from.day);
  final b = DateTime(to.year, to.month, to.day);
  return (b.difference(a).inHours / 24).round();
}

/// Сколько дней прошло с начала [start] к [now], клетками календаря. Нет даты
/// или она в будущем — 0.
///
/// Для любого счётчика «вместе N дней». Открытка и виджет «Статистика
/// отношений» считали полные сутки от часа начала: в день годовщины главный
/// экран уже поздравлял, а открытка писала 364 (обращение 418, 22.10.2026).
/// Дни на паузе ([pauses]) не засчитываются.
int daysSinceStart(DateTime? start, DateTime now, {required CounterPauses pauses}) {
  if (start == null) return 0;
  final days = calendarDaysBetween(start, now) - pauses.daysOff(start, now);
  return days < 0 ? 0 : days;
}

/// Сколько дней до ближайшей годовщины начала [start]; в сам день — 0.
/// 29 февраля в обычный год приходится на 1 марта (так нормализует `DateTime`).
int daysToNextAnniversary(DateTime start, {DateTime? now}) {
  final today = _dayOf(now ?? DateTime.now());
  var next = DateTime(today.year, start.month, start.day);
  if (next.isBefore(today)) next = DateTime(today.year + 1, start.month, start.day);
  return calendarDaysBetween(today, next);
}

/// Предлагать ли вести «Дни вместе» от только что введённой годовщины.
///
/// Раньше предлагали только перенос НАЗАД: годовщина раньше даты таймера.
/// Живой случай 23.09.2026: годовщину ввели с годом 2003, согласились вести
/// счёт от неё, таймер ушёл на 17.07.2003. Год исправили на 2026, а
/// предложения не было, и счётчик застрял на 8467 днях. Таймер после такого
/// согласия ещё и считается правленым, поэтому [coupleStartDate] годовщину уже
/// не слушает.
///
/// Правило:
///  * годовщина в будущем или на том же дне, что таймер, — не предлагаем;
///  * годовщина раньше таймера — предлагаем, как и прежде;
///  * позже таймера — только если таймер стоит ровно на [previousAnniversary]:
///    туда его поставило это же предложение, и исправление годовщины должно
///    его сдвинуть. Таймер, выставленный отдельно, вперёд не трогаем.
///
/// Дни сравниваются без часов: в таймере бывает время, в годовщине нет.
bool shouldOfferCounterFromAnniversary({
  required DateTime anniversary,
  required DateTime timerStart,
  DateTime? previousAnniversary,
  DateTime? now,
}) {
  final a = _dayOf(anniversary);
  final today = _dayOf(now ?? DateTime.now());
  if (a.isAfter(today)) return false;
  final t = _dayOf(timerStart);
  if (a == t) return false;
  if (a.isBefore(t)) return true;
  return previousAnniversary != null && _sameDay(previousAnniversary, t);
}

DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Один ли это календарный день. Час создания пары и час в таймере разные —
/// сравнивать надо дни.
bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Дней вместе на [now] (по умолчанию — сейчас). null — считать не от чего.
/// Дата в будущем даёт 0, а не отрицательное число.
///
/// [pauses] обязательны нарочно: экран, который о них забудет, не соберётся, а
/// не покажет рядом с замершим числом своё, растущее.
int? coupleDaysTogether({
  required CounterPauses pauses,
  DateTime? timerStart,
  DateTime? groupStart,
  DateTime? anniversary,
  DateTime? now,
}) {
  final start = coupleStartDate(
    timerStart: timerStart,
    groupStart: groupStart,
    anniversary: anniversary,
    now: now,
  );
  if (start == null) return null;
  return daysSinceStart(start, now ?? DateTime.now(), pauses: pauses);
}

/// Дата, от которой считает виджет «Дней вместе».
///
/// Пользовательский таймер («до встречи», «до отпуска») виджет показывает как
/// есть — его выбрали осознанно. Во всех остальных случаях дата берётся общим
/// правилом [coupleStartDate], тем же, что на главной, в профиле и на экране
/// виджетов.
///
/// Пока этого правила здесь не было, виджет при незагруженных таймерах падал
/// на дату коннекта: пара с годовщиной 17 февраля видела на рабочем столе
/// «9 дней» и 22 августа, а в приложении 196 дней и 17 февраля (жалоба
/// 01.09.2026 — «это не наша дата, и такое уже второй раз»). Дата коннекта
/// вообще не должна показываться одна: она значит лишь день, когда пара
/// сошлась в приложении.
DateTime? widgetDaysStart({
  DateTime? customTimerStart,
  DateTime? systemTimerStart,
  DateTime? groupStart,
  DateTime? anniversary,
}) {
  if (customTimerStart != null) return customTimerStart;
  return coupleStartDate(
    timerStart: systemTimerStart,
    groupStart: groupStart,
    anniversary: anniversary,
  );
}
