import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/fortune_service.dart';
import 'package:love_app/widgets/fortune/fortune_layer.dart';
import 'package:love_app/widgets/fortune/fortune_tabs.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Гадание в приложении (24.12.2026): договор со страницей и вкладки.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => FortuneService.instance.debugSend = null);

  FortuneController make({bool plus = false}) => FortuneController(
        host: FortuneHost(
          groupId: 'g1',
          partnerName: 'Катя',
          plus: () => plus,
          noAd: () => false,
          showAd: () async => const FortuneAd(text: 'Нет ролика'),
          openPlus: () async => true,
        ),
      );

  Map<String, dynamic> item(String uid, List<String> who, {int age = 0}) => {
        'id': 'r1',
        'uid': uid,
        'c': [for (final w in who) {'id': 'sun', 'w': w, 'k': 'love'}],
        'at': DateTime.now().millisecondsSinceEpoch - age,
      };

  test('гадание открыто, только когда сервер назвал страницу', () {
    expect(FortuneService.isOpen({'on': true, 'page': 'v0123456789ab'}), isTrue);
    expect(FortuneService.isOpen({'on': true, 'page': ''}), isFalse);
    expect(FortuneService.isOpen({'on': true, 'page': '../x'}), isFalse);
    expect(FortuneService.isOpen({'on': false, 'page': 'v0123456789ab'}), isFalse);
    expect(FortuneService.isOpen(null), isFalse);
  });

  test('обрыв связи и отказ сервера страница различает', () async {
    FortuneService.instance.debugSend = (_) async => throw ClientException(statusCode: 0);
    expect(await FortuneService.instance.api('g1', {'op': 'ask'}), {'net': true});
    FortuneService.instance.debugSend = (_) async => throw ClientException(statusCode: 502);
    expect(await FortuneService.instance.api('g1', {'op': 'ask'}), {'net': true});
    FortuneService.instance.debugSend =
        (_) async => throw ClientException(statusCode: 400, response: {'error': 'bad stone'});
    expect(await FortuneService.instance.api('g1', {'op': 'ask'}), {'error': 'bad stone'});
  });

  test('пара и пояс добавляются к запросу страницы, подменить пару она не может', () async {
    Map<String, dynamic>? sent;
    FortuneService.instance.debugSend = (b) async {
      sent = b;
      return {'ok': true};
    };
    await FortuneService.instance.api('g1', {'op': 'card', 'groupId': 'чужая'});
    expect(sent!['groupId'], 'g1');
    expect(sent!['tz'], DateTime.now().timeZoneOffset.inMinutes);
  });

  test('состояние остаётся на телефоне: стол открывается без сети', () async {
    FortuneService.instance.debugSend = (_) async => {'on': true, 'page': 'v0123456789ab', 'day': '2026-12-24'};
    await FortuneService.instance.api('g1', {'op': 'state'});
    await pumpEventQueue();
    expect((await FortuneService.instance.cached('g1'))!['day'], '2026-12-24');
    expect(await FortuneService.instance.cached('g2'), isNull);
  });

  test('точка: партнёр вытянул карту, а моей нет', () {
    final now = DateTime.now();
    bool dot(List<Map<String, dynamic>> items) => FortuneController.dotOf({'items': items}, 'me', now);
    expect(dot([item('her', ['her'])]), isTrue);
    expect(dot([item('her', ['her', 'me'])]), isFalse);
    expect(dot([item('me', ['me'])]), isFalse);
    expect(dot([item('her', ['her'], age: const Duration(days: 4).inMilliseconds)]), isFalse);
  });

  test('стол готовится заранее тому, кто гадал на этой неделе', () {
    final now = DateTime.now();
    bool worth(List<Map<String, dynamic>> items) => FortuneController.plays({'items': items}, 'me', now);
    expect(worth([item('her', ['her']), item('me', ['me'])]), isTrue);
    expect(worth([item('her', ['her', 'me'])]), isTrue, reason: 'вытянул карту в гадании партнёра');
    expect(worth([item('her', ['her'])]), isFalse);
    expect(worth([item('me', ['me'], age: const Duration(days: 8).inMilliseconds)]), isFalse);
    expect(worth([]), isFalse);
  });

  test('страница получает имя, Плюс, день и прошлое состояние, но не токен', () async {
    final b = await make(plus: true).handle('boot', null, const EdgeInsets.only(top: 40, bottom: 20)) as Map;
    expect(b['partner'], 'Катя');
    expect(b['plus'], isTrue);
    expect(b['pair'], 'g1');
    expect(b['insets'], {'top': 40.0, 'bottom': 20.0});
    expect(b['today'], FortuneController.dayKey(DateTime.now()));
    expect(b.keys.any((k) => k.toString().toLowerCase().contains('token')), isFalse);
  });

  test('ролика нет — страница узнаёт почему', () async {
    final r = await make().handle('ad', null, EdgeInsets.zero) as Map;
    expect(r['ok'], isFalse);
    expect(r['text'], 'Нет ролика');
  });

  test('показ и уход страницы', () async {
    final c = make();
    var leaving = 0;
    c.onLeaving = () => leaving++;
    await c.handle('ready', null, EdgeInsets.zero);
    expect(c.ready, isTrue);
    await c.handle('shown', null, EdgeInsets.zero);
    expect(c.shown && FortuneController.atTable, isTrue);
    await c.handle('leaving', null, EdgeInsets.zero);
    await c.handle('chest', null, EdgeInsets.zero);
    expect(c.shown || FortuneController.atTable, isFalse);
    expect(leaving, 1);
    await c.handle('dot', true, EdgeInsets.zero);
    expect(c.dot, isTrue);
  });

  // Родное окно страницы на Android одно на всё приложение (24.12.2026:
  // старый экран закрывался и уносил окно нового, вход висел на шаре).
  group('окно страницы', () {
    const channel = MethodChannel('love_app/fortune');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late bool alive;
    late List<String> calls;

    setUp(() {
      alive = false;
      calls = [];
      messenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c.method);
        switch (c.method) {
          case 'create':
            return alive = true;
          case 'destroy':
            alive = false;
            return true;
          case 'now' || 'enter':
            return alive;
        }
        return null;
      });
    });
    tearDown(() {
      FortuneController.drop();
      messenger.setMockMethodCallHandler(channel, null);
    });

    Future<void> says(String name, [Future<void> Function() settle = pumpEventQueue]) async {
      await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall('call', {'name': name, 'data': 'null'})), (_) {});
      await settle();
    }

    Future<FortuneController> opened() async {
      final c = FortuneController.take(make().host)..page = 'v0123456789ab';
      await c.prepare();
      return c;
    }

    test('падение стола: отчёт принимается и окно не трогает', () async {
      final c = await opened();
      await says('ready');
      calls.clear();
      await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(const MethodCall('crashed', 'java.lang.IllegalStateException: x\n\tat y')), (r) {
        expect(channel.codec.decodeEnvelope(r!), isNull);
      });
      expect(calls, isEmpty);
      expect(await c.enter(() async => null, now: true).timeout(const Duration(milliseconds: 50), onTimeout: () => true), isTrue);
    });

    // Владелец 27.12.2026: «обновляется не с первого раза, полностью
    // перезапустил — и всё равно». Новая версия приходила, пока грузилась
    // прошлая, и открывалась прошлая.
    test('новая версия страницы пришла, пока грузится прошлая, — открывается новая', () async {
      final urls = <String>[];
      messenger.setMockMethodCallHandler(channel, (c) async {
        if (c.method == 'create') urls.add((c.arguments as Map)['url'] as String);
        return true;
      });
      final c = await opened();
      expect(urls.single, contains('v0123456789ab'));
      FortuneService.instance.debugSend = (_) async => {'on': true, 'page': 'vnewnewnew01', 'items': []};
      await c.refresh();
      await pumpEventQueue();
      expect(urls.last, contains('vnewnewnew01'));
      expect((await SharedPreferences.getInstance()).getString('fortune_warm'), contains('vnewnewnew01'));
    });

    test('новая версия пришла за столом: стол не дёргается, следующий запуск готовит новую', () async {
      final c = await opened();
      await says('ready');
      await says('shown');
      calls.clear();
      FortuneService.instance.debugSend = (_) async => {'on': true, 'page': 'vnewnewnew01', 'items': []};
      await c.refresh();
      await pumpEventQueue();
      expect(calls, isNot(contains('create')));
      expect((await SharedPreferences.getInstance()).getString('fortune_warm'), contains('vnewnewnew01'));
    });

    test('старый экран закрылся позже нового — окно нового цело', () async {
      for (final wasReady in [true, false]) {
        final old = await opened();
        if (wasReady) await says('ready');
        final fresh = await opened();
        calls.clear();
        old.release();
        await pumpEventQueue();
        expect(calls, isNot(contains('destroy')), reason: 'готова была: $wasReady');
        await says('ready');
        expect(fresh.ready, isTrue, reason: 'страница отвечает новому экрану');
        final entered = fresh.enter(() async => null, now: true);
        await pumpEventQueue();
        await says('shown');
        expect(await entered, isTrue);
        // Экран закрылся сам: страница остаётся наготове живой.
        calls.clear();
        fresh.release();
        await pumpEventQueue();
        expect(calls, isNot(contains('destroy')), reason: 'наготове, готова была: $wasReady');
        FortuneController.drop();
        await pumpEventQueue();
        expect(calls, contains('destroy'));
      }
    });

    test('страница наготове осталась без окна — вход заводит новое', () async {
      final c = await opened();
      await says('ready');
      alive = false;
      calls.clear();
      final entered = c.enter(() async => null, now: true);
      await pumpEventQueue();
      expect(calls, contains('create'));
      await says('ready');
      await says('shown');
      expect(await entered, isTrue);
      expect(c.shown, isTrue);
      c.dispose();
    });

    testWidgets('страница не загрузилась — следующее нажатие заводит окно с нуля', (tester) async {
      final c = await opened();
      bool? done;
      unawaited(c.enter(() async => null, now: true).then((v) => done = v));
      await tester.pump(const Duration(seconds: 26));
      expect(done, isFalse);
      calls.clear();
      unawaited(c.enter(() async => null, now: true));
      await tester.pump();
      expect(calls, contains('create'));
      await tester.pump(const Duration(seconds: 26));
      c.dispose();
    });

    // 26.12.2026: стол весит 6 МБ, и после обновления он качается с нуля. На
    // слабой сети 25 секунд проходили посреди загрузки: «Гадание не загрузилось».
    testWidgets('страница ещё качается — вход ждёт, а замерла — отпускает', (tester) async {
      final c = await opened();
      bool? done;
      unawaited(c.enter(() async => null, now: true).then((v) => done = v));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 20));
        expect(done, isNull, reason: 'прошло ${(i + 1) * 20} с, страница качается');
        await says('load', tester.pump);
      }
      await tester.pump(const Duration(seconds: 26));
      expect(done, isFalse, reason: 'загрузка встала');
      c.dispose();
    });

    testWidgets('экран закрыли, пока страница качается, — вход кончается сразу', (tester) async {
      final c = await opened();
      bool? done;
      unawaited(c.enter(() async => null, now: true).then((v) => done = v));
      await tester.pump(const Duration(seconds: 2));
      c.release();
      await tester.pump();
      expect(done, isFalse);
    });

    testWidgets('страница не показалась — вход кончается, а не висит', (tester) async {
      final c = await opened();
      await says('ready', tester.pump);
      bool? done;
      unawaited(c.enter(() async => null, now: true).then((v) => done = v));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(done, isNull);
      await tester.pump(const Duration(seconds: 8));
      await tester.pump();
      expect(done, isFalse);
      expect(c.ready, isFalse, reason: 'следующее нажатие заведёт окно заново');
      c.dispose();
    });
  });

  test('вибрация: паузы молчат, короткое тише долгого', () {
    final w = FortuneHaptics.wave([30, 40, 70]);
    expect(w.timings, [30, 40, 70]);
    expect(w.amps[1], 0);
    expect(w.amps[0], lessThan(w.amps[2]));
    expect(FortuneHaptics.wave(8).amps.single, lessThan(100));
    expect(FortuneHaptics.wave('x').timings, isEmpty);
    expect(FortuneHaptics.wave([0]).timings, isEmpty);
  });

  test('блок на главной помнит, откуда ушли, отдельно для каждой пары', () async {
    final f = FortuneService.instance;
    expect(await f.lastWasTable('g1'), isFalse);
    var told = 0;
    void tell() => told++;
    f.placeChanged.addListener(tell);
    addTearDown(() => f.placeChanged.removeListener(tell));
    await f.leftFrom('g1', table: true);
    expect(told, 1);
    expect(await f.lastWasTable('g1'), isTrue);
    expect(await f.lastWasTable('g2'), isFalse);
    await f.leftFrom('g1', table: false);
    expect(await f.lastWasTable('g1'), isFalse);
  });

  test('шар на блоке — как на столе пары', () {
    expect(FortuneService.ballUrl(null), endsWith('ball_ny.webp'));
    expect(FortuneService.ballUrl({'pair': {'table': ''}}), endsWith('ball_ny.webp'));
    expect(FortuneService.ballUrl({'pair': {'table': 'plain'}}), endsWith('ball_plain.webp'));
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('вкладки не вылезают: $width, шрифт 1,3', (tester) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var taps = 0;
      await tester.pumpWidget(MaterialApp(
        builder: (c, child) =>
            MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!),
        home: Scaffold(
          appBar: AppBar(
            leading: const BackButton(),
            centerTitle: true,
            titleSpacing: 0,
            actions: [IconButton(onPressed: () {}, icon: const Icon(Icons.volume_up_rounded))],
            title: FortuneTabs(chest: 'Сундук', fortune: 'Гадание', telling: false, dot: true, onFortune: () => taps++),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Гадание'));
      expect(taps, 1);
    });
  }
}
