import '../dict_strings.dart' show trKey;
import '../utils/pair_time.dart';

/// «Наше время» (12.12.2026): карточка с часами пары. Владелец: «в
/// настройках возможность выбрать часовые пояса… видно часы», потом «если
/// смахивать аватарки вниз, то отображение». Каждая пятая пара живёт в
/// разных поясах (замер: 6,4 тысячи из 33,5 тысячи активных). Пояс партнёра —
/// из его записи виджета (`zone`, TOG-48).

enum DayPart { morning, day, evening, night }

/// Время суток по часу: утро 5–11, день 12–17, вечер 18–22, ночь 23–4.
DayPart dayPartOf(int hour) {
  if (hour >= 5 && hour <= 11) return DayPart.morning;
  if (hour >= 12 && hour <= 17) return DayPart.day;
  if (hour >= 18 && hour <= 22) return DayPart.evening;
  return DayPart.night;
}

/// Ключ строки времени суток.
String dayPartKey(DayPart p) => switch (p) {
      DayPart.morning => 'ptMorning',
      DayPart.day => 'ptDay',
      DayPart.evening => 'ptEvening',
      DayPart.night => 'ptNight',
    };

/// Моё время, время партнёра и разница (плюс — у партнёра позже). null — пояс
/// партнёра неизвестен или такой же, как мой: показывать нечего.
({DateTime mine, DateTime theirs, Duration diff})? pairTimeOf(String? partnerZone, {DateTime? now}) {
  final offset = PairTime.zoneToDuration(partnerZone);
  if (offset == null) return null;
  final moment = now ?? DateTime.now();
  final diff = offset - moment.timeZoneOffset;
  if (diff == Duration.zero) return null;
  // Время партнёра — как будто часы на стене у него: UTC плюс его смещение.
  final u = moment.toUtc().add(offset);
  final theirs = DateTime(u.year, u.month, u.day, u.hour, u.minute, u.second);
  final mine = DateTime(moment.year, moment.month, moment.day, moment.hour, moment.minute, moment.second);
  return (mine: mine, theirs: theirs, diff: diff);
}

/// «Аня: на 4 ч позже», «Аня: на 5 ч 30 мин раньше». Имя без падежа.
String pairTimeDiffText(Duration diff, String name) {
  final m = diff.abs().inMinutes;
  final h = m ~/ 60, rest = m % 60;
  final d = [
    if (h > 0) trKey('ptH').replaceAll('{n}', '$h'),
    if (rest > 0) trKey('ptMin').replaceAll('{n}', '$rest'),
  ].join(' ');
  return trKey(diff.isNegative ? 'ptEarlier' : 'ptLater').replaceAll('{name}', name).replaceAll('{d}', d);
}

/// `HH:MM`.
String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
