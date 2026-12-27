import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/pair_countries.dart';
import '../models/trip.dart';
import 'centrifugo_service.dart';
import 'pocketbase_service.dart';

/// Страны открытой пары: сразу из памяти телефона, потом свежие с сервера
/// (`/api/group/countries`, hotpath/countries.py), дальше — событиями канала.
/// Своя правка видна сразу; без сети она ждёт в очереди на телефоне и уходит
/// при следующей связи.
class CountriesService extends ChangeNotifier {
  CountriesService._();
  static final CountriesService instance = CountriesService._();

  /// Подмена запроса в тестах.
  @visibleForTesting
  Future<Map<String, dynamic>> Function(Map<String, dynamic> body)? debugSend;

  String _group = '', _me = '', _partner = '';
  PairCountries _data = PairCountries.empty;
  RtUnsub? _unsub;
  Timer? _retry;
  bool _sending = false;
  int _turn = 0;

  String get groupId => _group;

  /// Журнал поездок пары.
  TripBook _trips = TripBook.empty;
  TripBook get trips => _trips;

  /// На эти подсказки ответили «Не сейчас» — на этом телефоне.
  Set<String> _hushed = const {};
  bool isHushed(TripGuess g) => _hushed.contains(g.key);
  PairCountries get data => _data;

  /// Мечта сбылась: код страны, которую хотели оба. Экран карты показывает
  /// «Италия теперь ваша» и забирает код ([takeDream]).
  String? _dream;
  String? get dream => _dream;
  String? takeDream() {
    final d = _dream;
    _dream = null;
    return d;
  }

  String get _cacheKey => 'countries_v1:$_group:$_me';
  String get _apartKey => 'countries_apart_v1:$_group';
  String get _hushKey => 'trips_hushed_v1:$_group';
  String get _seenKey => 'countries_dreams_v1:$_group';
  String get _outKey => 'countries_out_v1:$_me';

  Future<void> bind(String groupId, String me, String partner) async {
    if (_group == groupId && _me == me && _partner == partner) {
      unawaited(refresh());
      return;
    }
    final turn = ++_turn;
    _unsub?.call();
    _unsub = null;
    _group = groupId;
    _me = me;
    _partner = partner;
    _data = PairCountries.empty;
    _trips = TripBook.empty;
    _hushed = const {};
    _dream = null;
    notifyListeners();
    if (groupId.isEmpty || me.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    if (turn != _turn) return;
    try {
      final raw = p.getString(_cacheKey);
      if (raw != null) {
        final j = (jsonDecode(raw) as Map).cast<String, dynamic>();
        _data = PairCountries.fromServer(j, me: me, partnerUid: partner)
            .copyWith(memoryMine: _data.memoryMine, memoryPartner: _data.memoryPartner);
        _trips = TripBook.fromServer(j);
      }
    } catch (e) {
      debugPrint('countries: кэш не прочитан: $e');
    }
    _data = _data.copyWith(apart: (p.getStringList(_apartKey) ?? const []).toSet());
    _hushed = (p.getStringList(_hushKey) ?? const []).toSet();
    _replayOut(p);
    notifyListeners();
    unawaited(refresh());
    if (debugSend != null) return;
    try {
      final un = await CentrifugoService.instance.subscribeDelta('pair:$groupId', 'countries', (e) {
        final r = e.record;
        if (r != null) onRecord(r.data);
      });
      if (turn != _turn) {
        un();
      } else {
        _unsub = un;
      }
    } catch (e) {
      debugPrint('countries: подписка не удалась: $e');
    }
  }

  Future<Map<String, dynamic>> _send(Map<String, dynamic> body) async {
    final d = debugSend;
    if (d != null) return d(body);
    final r = await PocketBaseService().pb.send('/api/group/countries', method: 'POST', body: body);
    return (r as Map).cast<String, dynamic>();
  }

  Future<void> refresh() async {
    final g = _group, turn = _turn;
    if (g.isEmpty) return;
    await _pump();
    try {
      final r = await _send({'groupId': g, 'op': 'state'});
      if (turn != _turn || r['ok'] != true) return;
      _data = PairCountries.fromServer(r, me: _me, partnerUid: _partner)
          .copyWith(memoryMine: _data.memoryMine, memoryPartner: _data.memoryPartner, apart: _data.apart);
      _trips = TripBook.fromServer(r);
      final p = await SharedPreferences.getInstance();
      if (turn != _turn) return;
      _replayOut(p);
      await _lookForDream(p);
      await _save(p);
      notifyListeners();
    } catch (e) {
      debugPrint('countries: состояние не пришло: $e');
    }
  }

  /// Партнёр отметил общую мечту, пока меня не было: поздравляем при первом
  /// открытии, один раз и не спустя месяц.
  Future<void> _lookForDream(SharedPreferences p) async {
    final seen = (p.getStringList(_seenKey) ?? const []).toSet();
    final since = DateTime.now().millisecondsSinceEpoch - const Duration(days: 14).inMilliseconds;
    for (final e in _data.together.entries) {
      if (!e.value.dream || seen.contains(e.key)) continue;
      if (e.value.by != _me && e.value.at > since) _dream ??= e.key;
      seen.add(e.key);
    }
    await p.setStringList(_seenKey, seen.toList());
  }

  Future<void> _markDream(String code) async {
    _dream = code;
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_seenKey, {...?p.getStringList(_seenKey), code}.toList());
  }

  @visibleForTesting
  void onRecord(Map<String, dynamic> r) {
    final what = r['what'];
    if (what == 'trip' || what == 'trip_del' || what == 'trip_put') {
      _trips = switch (what) {
        'trip' => switch (Trip.fromJson(r)) { final t? => _trips.withTrip(t), _ => _trips },
        'trip_del' => _trips.without(r['trip'] as String? ?? ''),
        _ => _trips.withPut([for (final id in (r['ids'] as List?) ?? const []) '$id'], r['trip'] as String?),
      };
      unawaited(SharedPreferences.getInstance().then(_save));
      notifyListeners();
      return;
    }
    final before = _data;
    _data = _data.applyRecord(r, me: _me);
    if (r['what'] == 'together' && r['on'] == true && r['dream'] == true && r['new'] == true && r['by'] != _me) {
      final code = r['code'] as String;
      if (before.kindOf(code) != CountryKind.together) unawaited(_markDream(code).then((_) => notifyListeners()));
    }
    unawaited(SharedPreferences.getInstance().then(_save));
    notifyListeners();
  }

  /// Страны, откуда есть воспоминания: считает экран карты.
  void setMemories(Set<String> mine, Set<String> partner) {
    if (setEquals(mine, _data.memoryMine) && setEquals(partner, _data.memoryPartner)) return;
    _data = _data.copyWith(memoryMine: mine, memoryPartner: partner);
    notifyListeners();
  }

  // ── Правки ──────────────────────────────────────────────────────────────

  Future<void> setBeen(String code, bool on, {int? year}) =>
      _apply(_data.markBeen(code, on, year: year), {'code': code, 'what': 'been', 'on': on, 'year': on ? year : null});

  Future<void> setWant(String code, bool on) =>
      _apply(_data.markWant(code, on), {'code': code, 'what': 'want', 'on': on});

  Future<void> setTogether(String code, bool on, {int? year}) async {
    final was = _data.kindOf(code);
    if (on && was == CountryKind.wantBoth) await _markDream(code);
    await _apply(
      _data.markTogether(code, on, year: year, by: _me, at: DateTime.now().millisecondsSinceEpoch),
      {'code': code, 'what': 'together', 'on': on, 'year': on ? year : null},
    );
  }

  /// «Нет» на «Были там вместе?» — больше об этой стране не спрашиваем.
  Future<void> answerApart(String code) async {
    _data = _data.copyWith(apart: {..._data.apart, code});
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_apartKey, _data.apart.toList());
  }

  // ── Журнал ──────────────────────────────────────────────────────────────

  /// Новая поездка или правка. Красит страну тут же, как это сделает сервер
  /// (`_поездка_страна` в hotpath).
  Future<void> setTrip(Trip t) async {
    final was = _trips.trips[t.id];
    final past = t.start == null || !t.start!.isAfter(dayOnly(DateTime.now()));
    if (past && t.both && _data.kindOf(t.code) == CountryKind.wantBoth) await _markDream(t.code);
    _trips = _trips.withTrip(t);
    if (past) _paint(t.code, t.who);
    if (was != null && (was.code != t.code || was.who != t.who)) _paint(was.code, was.who);
    await _queueTrip({'op': 'trip_set', 'trip': t.toJson()}, (q) => (q['trip'] as Map?)?['id'] == t.id && q['op'] == 'trip_set');
  }

  Future<void> removeTrip(String id) async {
    final t = _trips.trips[id];
    if (t == null) return;
    _trips = _trips.without(id);
    _paint(t.code, t.who);
    await _queueTrip({'op': 'trip_del', 'id': id}, (q) => q['op'] == 'trip_set' && (q['trip'] as Map?)?['id'] == id);
  }

  /// Переложить записи: в поездку, ни в какую (`''`) или снова по датам (null).
  Future<void> putMemories(List<String> ids, String? trip) async {
    if (ids.isEmpty) return;
    _trips = _trips.withPut(ids, trip);
    for (var i = 0; i < ids.length; i += 400) {
      await _queueTrip({
        'op': 'trip_put',
        'ids': ids.sublist(i, i + 400 > ids.length ? ids.length : i + 400),
        'trip': trip,
      }, (_) => false);
    }
  }

  Future<void> hush(TripGuess g) async {
    _hushed = {..._hushed, g.key};
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_hushKey, _hushed.toList());
  }

  /// Цвет страны по тому, что осталось в журнале.
  void _paint(String code, String who) {
    final left = [
      for (final t in _trips.inCountry(code))
        if (t.who == who) t,
    ];
    if (who == kTripBoth) {
      final years = [for (final t in left) ?t.start?.year];
      _data = _data.markTogether(code, left.isNotEmpty,
          year: years.isEmpty ? null : years.first, by: _me, at: DateTime.now().millisecondsSinceEpoch);
      return;
    }
    final mine = who == _me;
    final marks = {...(mine ? _data.mine : _data.partner)};
    final was = marks[code];
    if (left.isEmpty && (was == null || was.been <= 0)) return;
    marks[code] = CountryMark(
        been: left.isEmpty ? 0 : 1, year: was?.year, want: left.isEmpty && (was?.want ?? false));
    _data = mine ? _data.copyWith(mine: marks) : _data.copyWith(partner: marks);
  }

  Future<void> _queueTrip(Map<String, dynamic> edit, bool Function(Map<String, dynamic> q) replaces) async {
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    final out = _out(p)
      ..removeWhere((q) => q['groupId'] == _group && replaces(q))
      ..add({'groupId': _group, ...edit});
    await p.setString(_outKey, jsonEncode(out));
    await _save(p);
    await _pump();
  }

  Future<void> _apply(PairCountries next, Map<String, dynamic> edit) async {
    _data = next;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    // Одна страна — одна последняя правка каждого вида: «был, не был, был»
    // без сети уходит одним запросом.
    final out = _out(p)
      ..removeWhere((q) => q['groupId'] == _group && q['code'] == edit['code'] && q['what'] == edit['what'])
      ..add({'groupId': _group, 'op': 'set', ...edit});
    await p.setString(_outKey, jsonEncode(out));
    await _save(p);
    await _pump();
  }

  List<Map<String, dynamic>> _out(SharedPreferences p) {
    try {
      return [for (final q in jsonDecode(p.getString(_outKey) ?? '[]') as List) (q as Map).cast<String, dynamic>()];
    } catch (_) {
      return [];
    }
  }

  /// Неотправленное — поверх того, что пришло с сервера или из кэша.
  void _replayOut(SharedPreferences p) {
    for (final q in _out(p)) {
      if (q['groupId'] != _group) continue;
      switch (q['op']) {
        case 'trip_set':
          final t = Trip.fromJson((q['trip'] as Map).cast<String, dynamic>());
          if (t != null) {
            _trips = _trips.withTrip(t);
            _paint(t.code, t.who);
          }
          continue;
        case 'trip_del':
          final t = _trips.trips[q['id']];
          _trips = _trips.without(q['id'] as String);
          if (t != null) _paint(t.code, t.who);
          continue;
        case 'trip_put':
          _trips = _trips.withPut((q['ids'] as List).cast<String>(), q['trip'] as String?);
          continue;
      }
      final code = q['code'] as String, on = q['on'] == true, year = (q['year'] as num?)?.toInt();
      _data = switch (q['what']) {
        'been' => _data.markBeen(code, on, year: year),
        'want' => _data.markWant(code, on),
        _ => _data.markTogether(code, on, year: year, by: _me, at: DateTime.now().millisecondsSinceEpoch),
      };
    }
  }

  Future<void> _pump() async {
    if (_sending) return;
    _sending = true;
    _retry?.cancel();
    try {
      final p = await SharedPreferences.getInstance();
      while (true) {
        final out = _out(p);
        if (out.isEmpty) break;
        final q = out.first;
        try {
          await _send(q);
        } on ClientException catch (e) {
          // Отказ по правилам повтором не лечится, нет сети и сбой — ждут.
          if (e.statusCode < 400 || e.statusCode >= 500 || e.statusCode == 401 || e.statusCode == 429) rethrow;
          debugPrint('countries: правка отклонена: $e');
        }
        // Пока ждали ответ, эту же страну могли поправить ещё раз
        final now = _out(p)..removeWhere((x) => jsonEncode(x) == jsonEncode(q));
        await p.setString(_outKey, jsonEncode(now));
      }
    } catch (e) {
      debugPrint('countries: правка ждёт связи: $e');
      if (debugSend == null) _retry = Timer(const Duration(seconds: 20), () => unawaited(_pump()));
    } finally {
      _sending = false;
    }
  }

  Future<void> _save(SharedPreferences p) async {
    if (_group.isEmpty) return;
    await p.setString(_cacheKey, jsonEncode({..._data.toServer(me: _me, partnerUid: _partner), ..._trips.toServer()}));
  }

  @visibleForTesting
  void debugReset() {
    _turn++;
    _retry?.cancel();
    _group = _me = _partner = '';
    _data = PairCountries.empty;
    _trips = TripBook.empty;
    _hushed = const {};
    _dream = null;
    _sending = false;
    debugSend = null;
  }
}
