import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/pair_story.dart';
import 'package:love_app/screens/pair_story_screen.dart';
import 'package:love_app/services/pair_story_service.dart';
import 'package:love_app/widgets/fortune/fortune_layer.dart';
import 'package:love_app/widgets/story/pair_story_card_view.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Истории пары (31.12.2026): приложение знает только окно, остальное — сервер.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final service = PairStoryService.instance;
  var n = 0;

  Map<String, dynamic> item(String id, {String when = 'now', bool seen = false, Object? page = 'v0123456789ab'}) => {
        'id': id,
        'page': page,
        'when': when,
        'seen': seen,
        'card': {
          'bg': '#112233',
          'fg': '#FFEEDD',
          'title': {'ru': 'Ваш 2030', 'en': 'Your 2030'},
          'text': {'en': 'Any design, any words'},
          'button': {'ru': 'Смотреть'},
        },
      };

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    n++;
  });
  tearDown(() => service.debugSend = null);

  Future<void> give(List<Map<String, dynamic>> items, {List<String> letters = const []}) async {
    service.debugSend = (_) async => {'ok': true, 'items': items, 'letters': letters};
    await service.load('g$n', force: true);
  }

  group('список', () {
    test('битая запись не прячет остальные', () {
      final list = PairStory.listOf({
        'items': [item('../x'), item('ok1', page: '../../etc'), 5, null, item('y2030')],
      });
      expect(list.map((s) => s.id), ['y2030']);
    });

    test('плитка: свой язык, потом английский; чужой адрес узора отброшен', () {
      final c = PairStoryCard.fromMap({...item('a')['card'] as Map, 'pattern': 'https://evil.example/x.webp', 'fg': 'red'});
      expect(PairStoryCard.pick(c.title, 'ru'), 'Ваш 2030');
      expect(PairStoryCard.pick(c.text, 'ru'), 'Any design, any words');
      expect(PairStoryCard.pick(const {}, 'ru'), '');
      expect(c.pattern, isNull);
      expect(c.background, const Color(0xFF112233));
      expect(c.foreground, const PairStoryCard().foreground);
    });

    test('пару и мост ставит приложение, странице их не подменить', () async {
      Map<String, dynamic>? sent;
      service.debugSend = (b) async {
        sent = b;
        return {'ok': true};
      };
      await service.api('g1', {'op': 'facts', 'groupId': 'чужая', 'bridge': 99});
      expect(sent, {'op': 'facts', 'groupId': 'g1', 'bridge': PairStoryService.bridge});
    });

    test('обрыв связи и отказ сервера различаются', () async {
      service.debugSend = (_) async => throw ClientException(statusCode: 502);
      expect(await service.api('g1', {'op': 'did'}), {'net': true});
      service.debugSend = (_) async => throw ClientException(statusCode: 404, response: {'error': 'closed'});
      expect(await service.api('g1', {'op': 'did'}), {'error': 'closed'});
    });

    test('без сети остаётся прошлый список, чужая пара его не видит', () async {
      await give([item('y2030')]);
      final group = 'g$n';
      service.debugSend = (_) async => {'net': true};
      await service.load('other$n');
      expect(service.stories.value, isEmpty);
      await service.load(group);
      expect(service.stories.value.single.id, 'y2030');
    });

    test('письмо важнее свежей истории', () async {
      await give([item('y2031'), item('y2030', when: 'past', seen: true)], letters: ['y2030']);
      expect(service.current?.id, 'y2030');
      await give([item('y2031'), item('y2030', when: 'past')]);
      expect(service.current?.id, 'y2031');
      await give([item('y2030', when: 'past')]);
      expect(service.current, isNull);
    });
  });

  Future<void> pumpHome(WidgetTester t, {double width = 320, double scale = 1.3}) async {
    t.view.physicalSize = Size(width * 3, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: SingleChildScrollView(child: PairStoryHomeCard(groupId: 'g$n'))),
      ),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('плитка на главной: есть, досмотренной нет, с письмом снова есть', (t) async {
    await give([item('y2030')]);
    await pumpHome(t);
    expect(find.byType(PairStoryCardView), findsOneWidget);
    expect(t.takeException(), isNull);

    await give([item('y2030', seen: true)]);
    await t.pumpAndSettle();
    expect(find.byType(PairStoryCardView), findsNothing);

    await give([item('y2030', when: 'past', seen: true)], letters: ['y2030']);
    await t.pumpAndSettle();
    expect(find.byType(PairStoryCardView), findsOneWidget);
  });

  group('окно на Android', () {
    const channel = MethodChannel('love_app/fortune');
    late List<MethodCall> calls;

    Future<void> page(WidgetTester t, String name, [Object? data]) async {
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('call', {'name': name, 'data': jsonEncode(data)})),
        (_) {},
      );
      await t.pump();
    }

    Future<void> open(WidgetTester t) async {
      calls = [];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return c.method == 'eval' ? 'false' : true;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      final story = PairStory.fromMap(item('y2030'))!;
      service.debugSend = (_) async => {'ok': true, 'items': []};
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(onPressed: () => openPairStory(context, story: story, groupId: 'g$n'), child: const Text('go')),
        ),
      ));
      await t.tap(find.text('go'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    }

    Iterable<String> names() => calls.map((c) => c.method);

    testWidgets('готова — показать, закрыла — уйти и отдать окно', (t) async {
      if (!FortuneController.native) return;
      await open(t);
      final made = calls.firstWhere((c) => c.method == 'create').arguments as Map;
      expect(made['url'], startsWith('https://togetherly.day/stories/v0123456789ab/index.html?app=1&lang='));
      expect(made['color'], 0xFF112233);
      expect(PairStoryScreen.open, isTrue);
      expect(names(), isNot(contains('now')));
      await page(t, 'ready');
      expect(names(), contains('now'));
      await page(t, 'shown');
      await page(t, 'close');
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(PairStoryScreen), findsNothing);
      expect(names().last, 'destroy');
      expect(PairStoryScreen.open, isFalse);
    });

    testWidgets('страница молчит — ошибка и «Попробовать ещё раз»', (t) async {
      if (!FortuneController.native) return;
      await open(t);
      await t.pump(const Duration(seconds: 26));
      await t.pump();
      expect(find.byType(FilledButton), findsOneWidget);
      await t.tap(find.byType(FilledButton));
      await t.pump();
      expect(names().where((m) => m == 'create').length, 2);
      await page(t, 'ready');
      await page(t, 'shown');
      expect(find.byType(FilledButton), findsNothing);
      await page(t, 'close');
      await t.pump(const Duration(milliseconds: 400));
    });

    testWidgets('«назад» системы закрывает историю', (t) async {
      if (!FortuneController.native) return;
      await open(t);
      await page(t, 'ready');
      await page(t, 'shown');
      await t.binding.handlePopRoute();
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(PairStoryScreen), findsNothing);
      expect(calls.where((c) => c.method == 'eval').last.arguments, 'TG.back()');
    });
  });

  test('родное окно открывает истории и не выпускает наружу', () {
    // Разбор адреса живёт в Kotlin, здесь — что обе стороны говорят об одной папке.
    expect(PairStoryService.pageUrl(PairStory.fromMap(item('a'))!, lang: 'de'), contains('/stories/v0123456789ab/'));
  });
}
