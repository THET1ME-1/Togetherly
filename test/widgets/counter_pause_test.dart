// Пауза в счёте отношений глазами человека: карандаш → «Поставить на паузу» →
// день → «Сохранить» → подпись под кругом → «Продолжить».
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/counter_pause.dart';
import 'package:love_app/models/timer_item.dart';
import 'package:love_app/screens/expandable_timer_card.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/timer_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Timers extends TimerService {
  _Timers(this.items);
  List<TimerItem> items;
  @override
  List<TimerItem> get timers => items;
  @override
  TimerItem? get defaultTimer => items.first;
  @override
  Future<bool> updateTimer(TimerItem updated) async {
    items = [for (final t in items) t.id == updated.id ? updated : t];
    notifyListeners();
    return true;
  }
}

Future<void> _font(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  await (FontLoader(family)..addFont(file.readAsBytes().then(ByteData.sublistView))).load();
}

void main() {
  final today = DateTime.now();
  final start = DateTime(today.year, today.month, today.day - 213);
  final page = GlobalKey();

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({'app_language': 'ru'});
    await LocaleService.instance.init();
    await _font('Onest', 'assets/fonts/Onest.ttf');
    await _font('Unbounded', 'assets/fonts/Unbounded.ttf');
    await _font('MaterialIcons', '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  });

  Future<_Timers> pump(WidgetTester tester, List<TimerItem> items,
      {double width = 393, double scale = 1, Brightness brightness = Brightness.light}) async {
    tester.view.physicalSize = Size(width * 2, 900 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final service = _Timers(items);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: RepaintBoundary(key: page, child: child!),
      ),
      home: Scaffold(
        body: SafeArea(
          child: ExpandableTimerCard(
            theme: buildAppTheme(kPalettes[0], brightness),
            timerService: service,
            myAvatarUrl: '',
            partnerAvatarUrl: '',
            isPaired: true,
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 2));
    return service;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (Platform.environment['SHOT'] != '1') return;
    await tester.runAsync(() async {
      final b = page.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await b.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/counter-pause/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  TimerItem system([CounterPauses p = CounterPauses.none]) =>
      TimerItem(id: 'system', title: 'Мы', startDate: start, isSystem: true, isDefault: true, pauses: p);

  testWidgets('поставить на паузу и продолжить', (tester) async {
    final service = await pump(tester, [system()]);
    expect(find.textContaining('На паузе'), findsNothing);
    await tester.tap(find.byIcon(Icons.edit_rounded));
    await settle(tester);
    await shot(tester, '1-окно');
    await tester.tap(find.byKey(const Key('counter-pause')));
    await settle(tester);
    expect(find.text('С какого дня пауза?'), findsOneWidget);
    await shot(tester, '2-день');
    await tester.tap(find.text(LocaleService.current.done).last);
    await settle(tester);
    expect(find.textContaining('На паузе с'), findsOneWidget);
    await shot(tester, '3-на-паузе');
    expect(service.items.single.pauses.isPaused, isFalse, reason: 'до «Сохранить» — черновик');
    await tester.tap(find.text(LocaleService.current.saveSettings));
    await settle(tester);
    expect(service.items.single.pauses.isPaused, isTrue);
    expect(service.items.single.daysElapsed, 213);
    await shot(tester, '4-главная');

    // Подпись под кругом открывает то же окно; поставили и сняли в один день.
    await tester.tap(find.textContaining('На паузе с'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('counter-resume')));
    await settle(tester);
    await tester.tap(find.text(LocaleService.current.saveSettings));
    await settle(tester);
    expect(service.items.single.pauses.list, isEmpty);
    expect(find.textContaining('На паузе'), findsNothing);
  });

  testWidgets('прошлую паузу можно удалить, дни возвращаются', (tester) async {
    final p = CounterPauses.none
        .pauseFrom(DateTime(today.year, today.month, today.day - 20))
        .resumeOn(DateTime(today.year, today.month, today.day - 10));
    final service = await pump(tester, [system(p)]);
    expect(service.items.single.daysElapsed, 203);
    await tester.tap(find.byIcon(Icons.edit_rounded));
    await settle(tester);
    expect(find.textContaining('Пауза · 10'), findsOneWidget);
    await shot(tester, '5-прошлая');
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await settle(tester);
    await tester.tap(find.text(LocaleService.current.saveSettings));
    await settle(tester);
    expect(service.items.single.daysElapsed, 213);
  });

  testWidgets('у своего таймера паузы нет', (tester) async {
    await pump(tester, [TimerItem(id: 'x', title: 'Отпуск', startDate: start, isDefault: true)]);
    await tester.tap(find.byIcon(Icons.edit_rounded));
    await settle(tester);
    expect(find.byKey(const Key('counter-pause')), findsNothing);
  });

  testWidgets('все языки на 320 точках со шрифтом 1,3 не вылезают', (tester) async {
    addTearDown(() => LocaleService.instance.setLanguage(AppLanguage.ru));
    for (final lang in AppLanguage.values) {
      LocaleService.instance.setLanguage(lang);
      await pump(tester, [system(CounterPauses.none.pauseFrom(today))],
          width: 320, scale: 1.3, brightness: Brightness.dark);
      expect(tester.takeException(), isNull, reason: '${lang.name} главная');
      await tester.tap(find.byIcon(Icons.edit_rounded));
      await settle(tester);
      expect(tester.takeException(), isNull, reason: '${lang.name} окно');
      if (lang == AppLanguage.de) await shot(tester, '6-немецкий-320');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
