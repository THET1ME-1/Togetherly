import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/pair_countries.dart';
import 'package:love_app/models/trip.dart';
import 'package:love_app/services/countries_service.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final s = CountriesService.instance;
  late List<Map<String, dynamic>> sent;
  late Map<String, dynamic> server;
  var online = true;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    s.debugReset();
    sent = [];
    online = true;
    server = {'ok': true, 'people': {'a': <String, dynamic>{}, 'b': <String, dynamic>{}}, 'together': <String, dynamic>{}};
    s.debugSend = (b) async {
      if (!online) throw ClientException(statusCode: 0);
      if (b['op'] == 'set') sent.add(b);
      return b['op'] == 'state' ? server : {'ok': true};
    };
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('без сети правка видна сразу, ждёт и уходит при связи', () async {
    await s.bind('g', 'a', 'b');
    await settle();
    online = false;
    await s.setBeen('DEU', true, year: 2023);
    expect(s.data.kindOf('DEU'), CountryKind.me);
    expect(sent, isEmpty);
    // Приложение закрыли и открыли, сети всё нет: отметка на месте
    final send = s.debugSend;
    s.debugReset();
    s.debugSend = send;
    await s.bind('g', 'a', 'b');
    await settle();
    expect(s.data.kindOf('DEU'), CountryKind.me);
    online = true;
    await s.refresh();
    expect(sent.single, {'groupId': 'g', 'op': 'set', 'code': 'DEU', 'what': 'been', 'on': true, 'year': 2023});
  });

  test('передумал несколько раз без сети — уходит последнее', () async {
    await s.bind('g', 'a', 'b');
    await settle();
    online = false;
    await s.setWant('ITA', true);
    await s.setWant('ITA', false);
    await s.setWant('ITA', true);
    online = true;
    await s.refresh();
    expect(sent.length, 1);
    expect(sent.single['on'], isTrue);
  });

  test('отказ по правилам не держит очередь', () async {
    await s.bind('g', 'a', 'b');
    await settle();
    final ok = s.debugSend!;
    s.debugSend = (b) async => b['code'] == 'XXX' ? throw ClientException(statusCode: 400) : ok(b);
    await s.setWant('XXX', true);
    await s.setWant('ITA', true);
    expect(sent.map((q) => q['code']), ['ITA']);
  });

  test('мечта: у того, кто отметил, сразу; у партнёра — событием, один раз', () async {
    server['people'] = {'a': {'ITA': {'been': 0, 'want': true}}, 'b': {'ITA': {'been': 0, 'want': true}}};
    await s.bind('g', 'a', 'b');
    await settle();
    await s.setTogether('ITA', true, year: 2026);
    expect(s.takeDream(), 'ITA');
    expect(s.takeDream(), isNull);
    s.onRecord({'code': 'JPN', 'by': 'b', 'what': 'together', 'on': true, 'dream': true, 'new': true, 'at': 1});
    await settle();
    expect(s.takeDream(), 'JPN');
  });

  test('мечта, отмеченная партнёром без меня, поздравляет при открытии один раз', () async {
    server['together'] = {'ITA': {'year': 2026, 'by': 'b', 'dream': true, 'at': DateTime.now().millisecondsSinceEpoch}};
    await s.bind('g', 'a', 'b');
    await settle();
    expect(s.takeDream(), 'ITA');
    await s.refresh();
    expect(s.takeDream(), isNull);
  });

  test('«Нет» помнится, страны воспоминаний переживают ответ сервера', () async {
    await s.bind('g', 'a', 'b');
    await settle();
    s.setMemories({'ROU'}, {'ROU'});
    expect(s.data.ask, 'ROU');
    await s.answerApart('ROU');
    await s.refresh();
    expect(s.data.ask, isNull);
    expect(s.data.kindOf('ROU'), CountryKind.apart);
  });

  group('журнал', () {
    final all = <Map<String, dynamic>>[];
    Trip trip(String id, {String who = kTripBoth, int year = 2024}) => Trip.dated(
        id: id.padRight(15, '0'), code: 'ITA', who: who, exact: TripExact.day, start: DateTime(year, 5, 3), end: DateTime(year, 5, 9));

    setUp(() {
      all.clear();
      s.debugSend = (b) async {
        if (!online) throw ClientException(statusCode: 0);
        if (b['op'] != 'state') all.add(b);
        return b['op'] == 'state' ? server : {'ok': true};
      };
    });

    test('поездка красит страну, удалили последнюю — цвет ушёл', () async {
      await s.bind('g', 'a', 'b');
      await settle();
      await s.setTrip(trip('t1'));
      await s.setTrip(trip('t2', who: 'a'));
      expect(s.data.kindOf('ITA'), CountryKind.together);
      expect(s.data.yearOf('ITA'), 2024);
      await s.removeTrip(trip('t1').id);
      expect(s.data.kindOf('ITA'), CountryKind.me);
      await s.removeTrip(trip('t2').id);
      expect(s.data.kindOf('ITA'), CountryKind.none);
      expect([for (final q in all) q['op']], ['trip_set', 'trip_set', 'trip_del', 'trip_del']);
    });

    test('без сети: правки одной поездки уходят одной, после перезапуска всё на месте', () async {
      await s.bind('g', 'a', 'b');
      await settle();
      online = false;
      await s.setTrip(trip('t1', year: 2023));
      await s.setTrip(trip('t1', year: 2024));
      await s.putMemories(['m1'], trip('t1').id);
      final send = s.debugSend;
      s.debugReset();
      s.debugSend = send;
      await s.bind('g', 'a', 'b');
      await settle();
      expect(s.trips.trips.values.single.start!.year, 2024);
      expect(s.trips.put, {'m1': trip('t1').id});
      expect(s.data.kindOf('ITA'), CountryKind.together);
      online = true;
      await s.refresh();
      expect([for (final q in all) q['op']], ['trip_set', 'trip_put']);
      expect((all.first['trip'] as Map)['start'], '2024-05-03');
    });

    test('партнёр записал поездку, переложил и удалил — видно сразу', () async {
      await s.bind('g', 'a', 'b');
      await settle();
      final t = trip('t1');
      s.onRecord({...t.toJson(), 'what': 'trip'});
      s.onRecord({'what': 'trip_put', 'ids': ['m1'], 'trip': t.id});
      expect(s.trips.trips.keys, [t.id]);
      expect(s.trips.put['m1'], t.id);
      s.onRecord({'what': 'trip_put', 'ids': ['m1'], 'trip': null});
      expect(s.trips.put, isEmpty);
      s.onRecord({'what': 'trip_del', 'trip': t.id});
      expect(s.trips.trips, isEmpty);
    });

    test('хотели оба — мечта сбылась', () async {
      server = {
        'ok': true,
        'people': {'a': {'ITA': {'been': 0, 'want': true}}, 'b': {'ITA': {'been': 0, 'want': true}}},
        'together': <String, dynamic>{},
      };
      await s.bind('g', 'a', 'b');
      await settle();
      await s.setTrip(trip('t1'));
      expect(s.takeDream(), 'ITA');
    });

    test('«Не сейчас» помнится', () async {
      await s.bind('g', 'a', 'b');
      await settle();
      final g = TripGuess(code: 'ITA', start: DateTime.utc(2024), end: DateTime.utc(2024), ids: const ['m1'], authors: const {'a'});
      await s.hush(g);
      final send = s.debugSend;
      s.debugReset();
      s.debugSend = send;
      await s.bind('g', 'a', 'b');
      await settle();
      expect(s.isHushed(g), isTrue);
    });
  });
}
