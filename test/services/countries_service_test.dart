import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/pair_countries.dart';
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
}
