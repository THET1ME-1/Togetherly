import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:love_app/models/giant_tree.dart';
import 'package:love_app/screens/giant/giant_letter_screen.dart';
import 'package:love_app/services/giant_tree_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/giant/giant_emotions_sheet.dart';

GiantTreeMe _me({int place = 5, Map<String, String> picks = const {}, bool open = true}) => GiantTreeMe(
      uid: 'me',
      place: place,
      tier: place <= 3 ? 'forever' : place <= 10 ? 'month' : 'week',
      picks: picks,
      pickUntilMs: open ? DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch : 0,
      names: 'Аня и Саша',
    );

/// Экран, с которого открывается конверт: результат кнопки пишется в [got].
Widget _host(GiantTreeMe me, List<bool> got, {double width = 400, double textScale = 1, bool calm = false}) => MaterialApp(
      // Подмена над навигатором: иначе открытый поверх экран её не видит.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: calm),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async => got.add(await showGiantLetter(context, me: me)),
              child: const Text('открыть'),
            ),
          ),
        ),
      ),
    );

Future<void> _openRoute(WidgetTester t) async {
  await t.tap(find.text('открыть'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 1200)); // конверт влетел
}

void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  testWidgets('печать открывает письмо, кнопка ведёт к выбору эмоций', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 800));
    final got = <bool>[];
    await t.pumpWidget(_host(_me(), got));
    await _openRoute(t);
    expect(find.byKey(const Key('giant-seal')), findsOneWidget);
    await t.tap(find.byKey(const Key('giant-seal')));
    for (var i = 0; i < 70; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Togetherly+ на месяц'), findsWidgets);
    expect(find.textContaining('Аня и Саша, ваша игрушка'), findsWidgets);
    await t.tap(find.byKey(const Key('giant-letter-button')));
    await t.pump(const Duration(milliseconds: 400));
    expect(got, [true]);
    await t.binding.setSurfaceSize(null);
  });

  testWidgets('без касания письмо открывается само через шесть секунд', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 800));
    final got = <bool>[];
    await t.pumpWidget(_host(_me(place: 2), got));
    await _openRoute(t);
    for (var i = 0; i < 140; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Togetherly+ навсегда'), findsWidgets);
    await t.binding.setSurfaceSize(null);
  });

  testWidgets('выбор закрыт — кнопка «Готово» и без выбора эмоций', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 800));
    final got = <bool>[];
    await t.pumpWidget(_host(_me(picks: {'me': 'wish'}), got, calm: true));
    await t.tap(find.text('открыть'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    // Без анимаций письмо сразу развёрнуто.
    expect(find.text('Готово'), findsOneWidget);
    await t.tap(find.byKey(const Key('giant-letter-button')));
    await t.pump(const Duration(milliseconds: 400));
    expect(got, [false]);
    await t.binding.setSurfaceSize(null);
  });

  testWidgets('320 точек и крупный шрифт — ничего не вылезает', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    final got = <bool>[];
    await t.pumpWidget(_host(_me(place: 1), got, width: 320, textScale: 1.3, calm: true));
    await t.tap(find.text('открыть'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(t.takeException(), isNull);
    final button = t.getRect(find.byKey(const Key('giant-letter-button')));
    expect(button.left >= 0 && button.right <= 320 && button.bottom <= 640, isTrue, reason: '$button');
    await t.binding.setSurfaceSize(null);
  });

  group('лист выбора эмоции', () {
    tearDown(() => GiantTreeService.instance.client = null);

    Widget sheet(GiantTreeMe me) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: GiantEmotionsSheet(me: me, pairId: 'p1'))));

    testWidgets('выбор партнёра закрыт, своя уходит на сервер', (t) async {
      await t.binding.setSurfaceSize(const Size(400, 1400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      String? sent;
      GiantTreeService.instance.client = MockClient((r) async {
        expect(r.headers['Cookie'], 'tg_pair=p1');
        sent = (jsonDecode(r.body) as Map)['key'] as String;
        return http.Response(jsonEncode({'ok': true, 'picks': {'her': 'grr', 'me': sent}}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      });
      await t.pumpWidget(sheet(_me(picks: {'her': 'grr'})));
      expect(find.text('Партнёр'), findsOneWidget);
      await t.tap(find.byKey(const Key('giant-emo-grr')));
      await t.pump();
      expect(sent, isNull, reason: 'плитку партнёра не выбрать');
      await t.tap(find.byKey(const Key('giant-emo-cute')));
      await t.pump();
      await t.pump();
      expect(sent, 'cute');
      expect(find.text('Ваша'), findsOneWidget);
      expect(find.byKey(const Key('giant-emo-soon')), findsOneWidget);
    });

    testWidgets('партнёр успел раньше — строка об этом и свежий выбор', (t) async {
      await t.binding.setSurfaceSize(const Size(400, 1400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      GiantTreeService.instance.client = MockClient((r) async {
        if (r.method == 'POST') return http.Response(jsonEncode({'error': 'taken'}), 409);
        return http.Response(
            jsonEncode({'signed_in': true, 'uid': 'me', 'place': 5, 'tier': 'month', 'picks': {'her': 'wish'}, 'pick_until': DateTime.now().add(const Duration(days: 2)).millisecondsSinceEpoch}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      await t.pumpWidget(sheet(_me()));
      await t.tap(find.byKey(const Key('giant-emo-wish')));
      await t.pump();
      await t.pump();
      await t.pump();
      expect(find.text('Эту уже выбрал партнёр'), findsOneWidget);
      expect(find.text('Партнёр'), findsOneWidget);
    });
  });
}
