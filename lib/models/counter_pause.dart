import '../utils/couple_days.dart';

/// Пауза в счёте отношений: с дня [from] по день [to]; [to] пуст — ещё стоит.
///
/// Дни календарные, без часов и пояса: у обоих в паре одна и та же дата.
class CounterPause {
  const CounterPause({required this.from, this.to});

  final DateTime from;
  final DateTime? to;

  static CounterPause? _read(dynamic raw) {
    if (raw is! Map) return null;
    final from = DateTime.tryParse('${raw['from']}');
    if (from == null) return null;
    final to = raw['to'] == null ? null : DateTime.tryParse('${raw['to']}');
    if (raw['to'] != null && (to == null || !to.isAfter(from))) return null;
    return CounterPause(from: _day(from), to: to == null ? null : _day(to));
  }

  Map<String, String> toJson() => {
        'from': _text(from),
        if (to != null) 'to': _text(to!),
      };
}

/// Паузы таймера «Дней вместе» (26.12.2026, просьба людей: «чтоб счёт
/// отношений можно было поставить на паузу»).
///
/// Дата начала не меняется никогда, от неё живут годовщина и подпись «с 2
/// октября». Паузы лежат рядом и только отнимают дни: число стоит с дня
/// паузы, а после «Продолжить» идёт дальше с того же места.
class CounterPauses {
  const CounterPauses._(this.list);

  static const none = CounterPauses._([]);

  /// По порядку, без наложений; незаконченной бывает только последняя.
  final List<CounterPause> list;

  factory CounterPauses.fromJson(dynamic raw) {
    if (raw is! List) return none;
    final read = [
      for (final e in raw)
        if (CounterPause._read(e) case final p?) p,
    ]..sort((a, b) => a.from.compareTo(b.from));
    final out = <CounterPause>[];
    for (final p in read) {
      final last = out.lastOrNull;
      // Партнёры правили с двух телефонов: соседние куски сливаются, иначе
      // один день отнялся бы дважды.
      if (last != null && (last.to == null || !p.from.isAfter(last.to!))) {
        final end = last.to == null || p.to == null
            ? null
            : (p.to!.isAfter(last.to!) ? p.to : last.to);
        out[out.length - 1] = CounterPause(from: last.from, to: end);
      } else {
        out.add(p);
      }
    }
    return CounterPauses._(List.unmodifiable(out));
  }

  List<Map<String, String>> toJson() => [for (final p in list) p.toJson()];

  /// Пауза, которая стоит сейчас.
  CounterPause? get open {
    final last = list.lastOrNull;
    return last != null && last.to == null ? last : null;
  }

  bool get isPaused => open != null;

  /// Раньше этого дня новую паузу не поставить: начало отношений или конец
  /// прошлой паузы.
  DateTime earliest(DateTime start) {
    final end = list.lastOrNull?.to;
    final first = _day(start);
    return end != null && end.isAfter(first) ? end : first;
  }

  CounterPauses pauseFrom(DateTime day) {
    if (isPaused) return this;
    final end = list.lastOrNull?.to;
    final from = _day(day);
    return CounterPauses._(List.unmodifiable([
      ...list,
      CounterPause(from: end != null && end.isAfter(from) ? end : from),
    ]));
  }

  /// Счёт снова идёт: сегодня число прежнее, завтра на день больше.
  CounterPauses resumeOn(DateTime day) {
    final p = open;
    if (p == null) return this;
    final to = _day(day);
    return CounterPauses._(List.unmodifiable([
      ...list.take(list.length - 1),
      if (to.isAfter(p.from)) CounterPause(from: p.from, to: to),
    ]));
  }

  CounterPauses without(CounterPause pause) => CounterPauses._(
      List.unmodifiable([for (final p in list) if (!identical(p, pause)) p]));

  /// Сколько дней от [start] до [at] пришлось на паузы.
  int daysOff(DateTime start, DateTime at) => _off(start, at, withOpen: true);

  int _off(DateTime start, DateTime? at, {required bool withOpen}) {
    var off = 0;
    for (final p in list) {
      if (p.to == null && !withOpen) continue;
      final from = p.from.isBefore(_day(start)) ? _day(start) : p.from;
      final to = p.to == null || (at != null && p.to!.isAfter(_day(at))) ? _day(at!) : p.to!;
      final days = calendarDaysBetween(from, to);
      if (days > 0) off += days;
    }
    return off;
  }

  /// Дата, от которой до [at] ровно столько дней, сколько засчитано. Для
  /// подписей и вех, посчитанных на сегодня.
  DateTime countFrom(DateTime start, DateTime at) => _plus(start, daysOff(start, at));

  /// То же, но только с законченными паузами: виджет и круг считают сами, а
  /// стоящую паузу им задаёт [frozenAt].
  DateTime countStart(DateTime start) => _plus(start, _off(start, null, withOpen: false));

  /// Момент, на котором счёт стоит, или null, если идёт. Час взят у [start]:
  /// часы, минуты и секунды круга на паузе — нули.
  DateTime? frozenAt(DateTime start, DateTime now) {
    final p = open;
    if (p == null || p.from.isAfter(now)) return null;
    final day = p.from.isBefore(_day(start)) ? start : p.from;
    return DateTime(day.year, day.month, day.day, start.hour, start.minute, start.second, start.millisecond);
  }

  static DateTime _plus(DateTime d, int days) => days == 0
      ? d
      : DateTime(d.year, d.month, d.day + days, d.hour, d.minute, d.second, d.millisecond);
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

String _text(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
