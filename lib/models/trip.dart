/// Журнал поездок пары (макет 27.12.2026,
/// https://claude.ai/artifact/UcBwPjepMNWFD8amkNPi3m).
///
/// Какие воспоминания внутри поездки, никто не раскладывает: телефон считает
/// по стране и датам. На сервере лежит только переложенное руками.
library;

import 'dart:math' as math;

/// Насколько точно помнят даты.
enum TripExact { day, month, year, none }

const String kTripBoth = 'both';

/// Полночь этого дня без пояса — чтобы считать дни, а не часы: в ночь
/// перевода часов между соседними полуночами 23 часа.
DateTime dayOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

class Trip {
  const Trip({
    required this.id,
    required this.code,
    this.who = kTripBoth,
    this.exact = TripExact.none,
    this.start,
    this.end,
    this.title = '',
    this.note = '',
    this.cover = '',
    this.by = '',
    this.at = 0,
  });

  /// Даты приводятся к точности: месяц и год — от края до края.
  factory Trip.dated({
    required String id,
    required String code,
    String who = kTripBoth,
    required TripExact exact,
    DateTime? start,
    DateTime? end,
    String title = '',
    String note = '',
    String cover = '',
    String by = '',
    int at = 0,
  }) {
    final (a, b) = tripBounds(exact, start, end);
    return Trip(
        id: id, code: code, who: who, exact: a == null ? TripExact.none : exact, start: a, end: b, title: title, note: note, cover: cover, by: by, at: at);
  }

  final String id;
  final String code;

  /// [kTripBoth] или номер человека.
  final String who;
  final TripExact exact;
  final DateTime? start, end;
  final String title, note;

  /// Воспоминание, чьё фото на марке; пусто — первое с фото.
  final String cover;
  final String by;
  final int at;

  bool get both => who == kTripBoth;

  /// Дней в поездке; 0 — точных дат нет.
  int get days => exact == TripExact.day ? end!.difference(start!).inDays + 1 : 0;

  static Trip? fromJson(Map<String, dynamic> j) {
    final id = j['id'], code = j['code'];
    if (id is! String || code is! String || code.length != 3) return null;
    DateTime? day(Object? v) => v is String ? DateTime.tryParse('${v}T00:00:00Z') : null;
    return Trip.dated(
      id: id,
      code: code,
      who: j['who'] as String? ?? kTripBoth,
      exact: TripExact.values.asNameMap()[j['exact']] ?? TripExact.none,
      start: day(j['start']),
      end: day(j['end']),
      title: j['title'] as String? ?? '',
      note: j['note'] as String? ?? '',
      cover: j['cover'] as String? ?? '',
      by: j['by'] as String? ?? '',
      at: (j['at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'who': who,
        'exact': exact.name,
        'start': start?.toIso8601String().substring(0, 10),
        'end': end?.toIso8601String().substring(0, 10),
        'title': title,
        'note': note,
        'cover': cover,
        'by': by,
        'at': at,
      };

  Trip copyWith({String? title, String? note, String? cover}) => Trip(
      id: id,
      code: code,
      who: who,
      exact: exact,
      start: start,
      end: end,
      title: title ?? this.title,
      note: note ?? this.note,
      cover: cover ?? this.cover,
      by: by,
      at: at);
}

/// Границы поездки. То же правило на сервере — `trips.даты`.
(DateTime?, DateTime?) tripBounds(TripExact exact, DateTime? start, DateTime? end) {
  if (exact == TripExact.none || start == null) return (null, null);
  final a = dayOnly(start), b = dayOnly(end ?? start);
  return switch (exact) {
    TripExact.month => (DateTime.utc(a.year, a.month), DateTime.utc(a.year, a.month + 1, 0)),
    TripExact.year => (DateTime.utc(a.year), DateTime.utc(a.year, 12, 31)),
    _ => (a, b.isBefore(a) ? a : b),
  };
}

/// Номер новой поездки: 15 знаков, как у записей PocketBase.
String newTripId([math.Random? random]) {
  const abc = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final r = random ?? math.Random.secure();
  return [for (var i = 0; i < 15; i++) abc[r.nextInt(abc.length)]].join();
}

/// Воспоминание глазами журнала.
class TripMemo {
  TripMemo({required this.id, required DateTime at, required this.author, this.code}) : day = dayOnly(at);

  final String id;
  final DateTime day;
  final String author;

  /// Страна по точке; null — у записи нет места.
  final String? code;
}

/// Похоже на поездку, которой ещё нет в журнале.
class TripGuess {
  const TripGuess({required this.code, required this.start, required this.end, required this.ids, required this.authors});

  final String code;
  final DateTime start, end;
  final List<String> ids;
  final Set<String> authors;

  /// Одинаков на обоих телефонах и не зависит от того, сколько записей
  /// добавили следом.
  String get key => '$code:${ids.first}';
}

/// Все поездки пары и раскладка воспоминаний.
class TripBook {
  const TripBook({this.trips = const {}, this.put = const {}});

  static const empty = TripBook();

  final Map<String, Trip> trips;

  /// Переложенное руками: запись → поездка, пусто — ни в какую.
  final Map<String, String> put;

  factory TripBook.fromServer(Map<String, dynamic> j) => TripBook(
        trips: {
          for (final t in [for (final x in (j['trips'] as List?) ?? const []) ?Trip.fromJson((x as Map).cast<String, dynamic>())])
            t.id: t,
        },
        put: {for (final e in ((j['put'] as Map?) ?? const {}).entries) e.key as String: e.value as String? ?? ''},
      );

  Map<String, dynamic> toServer() => {
        'trips': [for (final t in trips.values) t.toJson()],
        'put': put,
      };

  TripBook withTrip(Trip t) => TripBook(trips: {...trips, t.id: t}, put: put);

  TripBook without(String id) => TripBook(
        trips: {...trips}..remove(id),
        put: {...put}..removeWhere((_, trip) => trip == id),
      );

  /// [trip] null — снова по датам.
  TripBook withPut(Iterable<String> ids, String? trip) => TripBook(
        trips: trips,
        put: {
          ...put,
          if (trip != null)
            for (final id in ids) id: trip,
        }..removeWhere((id, _) => trip == null && ids.contains(id)),
      );

  /// Поездки в страну, от первой к последней. Без дат — в начале: когда это
  /// было, никто не помнит.
  List<Trip> inCountry(String code) => [
        for (final t in trips.values)
          if (t.code == code) t,
      ]..sort(_byTime);

  /// Все поездки, новые первыми.
  List<Trip> get newestFirst => trips.values.toList()..sort((a, b) => _byTime(b, a));

  static int _byTime(Trip a, Trip b) {
    final x = a.start, y = b.start;
    if (x == null || y == null) return x == y ? a.at.compareTo(b.at) : (x == null ? -1 : 1);
    final n = x.compareTo(y);
    return n != 0 ? n : a.at.compareTo(b.at);
  }

  /// Какое это посещение страны; 0 — дат нет, номер не назвать.
  int numberOf(Trip t) =>
      t.start == null ? 0 : inCountry(t.code).where((x) => x.start != null).toList().indexWhere((x) => x.id == t.id) + 1;

  int daysIn(String code) {
    final seen = <DateTime>{};
    for (final t in inCountry(code)) {
      for (var i = 0; i < t.days; i++) {
        seen.add(t.start!.add(Duration(days: i)));
      }
    }
    return seen.length;
  }

  /// Воспоминание → поездка.
  Map<String, String> spread(Iterable<TripMemo> memos) {
    final dated = [
      for (final t in trips.values)
        if (t.start != null) t,
    ];
    final out = <String, String>{};
    for (final m in memos) {
      final hand = put[m.id];
      if (hand != null) {
        if (trips.containsKey(hand)) out[m.id] = hand;
        continue;
      }
      Trip? best;
      for (final t in dated) {
        if (fits(t, m) && (best == null || _closer(t, best))) best = t;
      }
      if (best != null) out[m.id] = best.id;
    }
    return out;
  }

  /// Запись снята в этой поездке. Без места — только у поездки с точными
  /// датами: заметка из отеля обычно без точки на карте.
  static bool fits(Trip t, TripMemo m) {
    final a = t.start, b = t.end;
    if (a == null || b == null || m.day.isBefore(a) || m.day.isAfter(b)) return false;
    if (!t.both && m.author != t.who) return false;
    return m.code == null ? t.exact == TripExact.day : m.code == t.code;
  }

  /// Из двух подходящих — короче, при равных — начатая позже.
  static bool _closer(Trip a, Trip b) {
    final x = a.end!.difference(a.start!), y = b.end!.difference(b.start!);
    return x != y ? x < y : a.start!.isAfter(b.start!);
  }

  /// Похоже на поездки: записи из одной страны подряд, без перерыва больше
  /// трёх дней, ни в одной поездке не лежат. [homes] — где пара живёт.
  List<TripGuess> guesses(Iterable<TripMemo> memos, {required Set<String> homes, Map<String, String>? spreaded}) {
    final inside = spreaded ?? spread(memos);
    final byCode = <String, List<TripMemo>>{};
    for (final m in memos) {
      final c = m.code;
      if (c == null || homes.contains(c) || inside.containsKey(m.id) || put.containsKey(m.id)) continue;
      (byCode[c] ??= []).add(m);
    }
    final out = <TripGuess>[];
    byCode.forEach((code, list) {
      list.sort((a, b) => a.day != b.day ? a.day.compareTo(b.day) : a.id.compareTo(b.id));
      var from = 0;
      for (var i = 1; i <= list.length; i++) {
        if (i < list.length && list[i].day.difference(list[i - 1].day).inDays <= 3) continue;
        final part = list.sublist(from, i);
        from = i;
        // Месяцы подряд — это уже жизнь там, а не поездка.
        if (part.last.day.difference(part.first.day).inDays > 60) continue;
        out.add(TripGuess(
          code: code,
          start: part.first.day,
          end: part.last.day,
          ids: [for (final m in part) m.id],
          authors: {for (final m in part) m.author},
        ));
      }
    });
    return out..sort((a, b) => b.end.compareTo(a.end));
  }
}

/// Страны, где живут: записи оттуда есть в пяти разных месяцах одного года.
/// Предлагать «поездку» домой каждую неделю нельзя.
Set<String> homeCountries(Iterable<TripMemo> memos, {int months = 5}) {
  final seen = <String, Set<int>>{};
  for (final m in memos) {
    final c = m.code;
    if (c != null) (seen[c] ??= {}).add(m.day.year * 12 + m.day.month);
  }
  return {
    for (final e in seen.entries)
      if (e.value.any((from) => e.value.where((x) => x >= from && x < from + 12).length >= months)) e.key,
  };
}
