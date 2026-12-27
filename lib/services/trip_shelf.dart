import '../models/memory.dart';
import '../models/pair_places.dart' show placeCover;
import '../models/trip.dart';
import 'map/country_shapes.dart';

/// Воспоминания, разложенные по поездкам: один расчёт на карту, журнал и
/// ленту.
class TripShelf {
  TripShelf._(this.book, this.memories, this.memos, this.where, this.homes);

  factory TripShelf.of(
    Iterable<Memory> all,
    TripBook book, {
    required CountryShapes? shapes,
    bool secretUnlocked = false,
  }) {
    final memories = <String, Memory>{
      for (final m in all)
        // Капсула до срока и секретное молчат и в журнале.
        if (!m.sealedNow() && !(m.isSecret && !secretUnlocked)) m.id: m,
    };
    final memos = [
      for (final m in memories.values)
        TripMemo(id: m.id, at: m.createdAt, author: m.authorUid, code: shapes == null ? null : countryOfMemory(m, shapes)),
    ];
    return TripShelf._(book, memories, memos, book.spread(memos), homeCountries(memos));
  }

  final TripBook book;
  final Map<String, Memory> memories;
  final List<TripMemo> memos;

  /// Запись → поездка.
  final Map<String, String> where;

  /// Страны, где пара живёт: туда поездок не предлагаем.
  final Set<String> homes;

  late final Map<String, List<Memory>> _byTrip = () {
    final out = <String, List<Memory>>{};
    where.forEach((id, trip) => (out[trip] ??= []).add(memories[id]!));
    for (final list in out.values) {
      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    return out;
  }();

  late final List<TripGuess> guesses = book.guesses(memos, homes: homes, spreaded: where);

  List<Memory> inside(Trip t) => _byTrip[t.id] ?? const [];

  /// Чьё фото на марке: выбранное, иначе первое с картинкой.
  String? coverOf(Trip t) {
    final picked = memories[t.cover];
    if (picked != null) {
      final url = placeCover(picked);
      if (url != null) return url;
    }
    for (final m in inside(t)) {
      final url = placeCover(m);
      if (url != null) return url;
    }
    return null;
  }

  String? codeOf(String memoryId) => _codes[memoryId];
  late final Map<String, String?> _codes = {for (final m in memos) m.id: m.code};
}

/// Поиск страны проходит сотни контуров, а координаты записи не меняются.
final Map<(double, double), String?> _countryMemo = {};

String? countryOfMemory(Memory m, CountryShapes shapes) {
  final lat = m.latitude, lng = m.longitude;
  if (lat == null || lng == null || (lat == 0 && lng == 0)) return null;
  if (_countryMemo.length > 20000) _countryMemo.clear();
  return _countryMemo.putIfAbsent((lat, lng), () => shapes.countryOf(lat, lng));
}
