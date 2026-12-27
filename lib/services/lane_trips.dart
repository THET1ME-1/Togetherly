import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/memory.dart';
import '../models/trip.dart';
import 'countries_service.dart';
import 'map/country_names.dart';
import 'map/country_shapes.dart';
import 'trip_shelf.dart';

/// Журнал поездок для ленты воспоминаний: контуры, отметки пары и готовая
/// раскладка. Пересчёт — только когда сменились записи или поездки.
class LaneTrips extends ChangeNotifier {
  CountryShapes? shapes;
  CountryNames? names;
  bool _on = false;

  /// Можно показывать: всё загружено, у пары есть партнёр.
  bool get ready => _on && shapes != null && names != null;

  Future<void> start(String group, String me, String partner) async {
    if (group.isEmpty || me.isEmpty || partner.isEmpty) return;
    _on = true;
    CountriesService.instance.addListener(notifyListeners);
    unawaited(CountriesService.instance.bind(group, me, partner));
    try {
      final got = await (CountryShapes.load(), CountryNames.load()).wait;
      shapes = got.$1;
      names = got.$2;
      if (_on) notifyListeners();
    } catch (e) {
      debugPrint('лента: журнал поездок не загрузился: $e');
    }
  }

  @override
  void dispose() {
    _on = false;
    CountriesService.instance.removeListener(notifyListeners);
    super.dispose();
  }

  TripShelf? _shelf;
  List<Memory>? _for;
  int _length = -1;
  bool _secret = false;

  TripShelf shelf(List<Memory> all, {required bool secretUnlocked}) {
    final book = CountriesService.instance.trips;
    final now = _shelf;
    if (now != null && identical(_for, all) && _length == all.length && identical(now.book, book) && _secret == secretUnlocked) {
      return now;
    }
    _for = all;
    _length = all.length;
    _secret = secretUnlocked;
    return _shelf = TripShelf.of(all, book, shapes: shapes, secretUnlocked: secretUnlocked);
  }

  /// Над какой записью стоит марка: над первой записью каждой поездки.
  Map<String, Trip> bands(TripShelf shelf, Iterable<Memory> shown) {
    final seen = <String>{};
    final out = <String, Trip>{};
    for (final m in shown) {
      final id = shelf.where[m.id];
      if (id != null && seen.add(id)) out[m.id] = shelf.book.trips[id]!;
    }
    return out;
  }

  /// Свежая подсказка для верха ленты. Старые ждут во вкладке «Поездки»:
  /// раскладывать поездки за пять лет, зайдя посмотреть фото, никто не просил.
  TripGuess? fresh(TripShelf shelf, {DateTime? now}) {
    final since = dayOnly(now ?? DateTime.now()).subtract(const Duration(days: 45));
    for (final g in open(shelf)) {
      if (g.end.isAfter(since)) return g;
    }
    return null;
  }

  List<TripGuess> open(TripShelf shelf) => [
        for (final g in shelf.guesses)
          if (!CountriesService.instance.isHushed(g)) g,
      ];
}
