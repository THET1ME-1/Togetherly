import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/widgets/home/pair_time_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  await (FontLoader(family)..addFont(file.readAsBytes().then(ByteData.sublistView))).load();
}

/// «Наше время» (12.12.2026): карточка из-под аватарок с часами пары.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'app_language': 'ru'});
    await LocaleService.instance.init();
    await _loadFont('Onest', 'assets/fonts/Onest.ttf');
    await _loadFont('Unbounded', 'assets/fonts/Unbounded.ttf');
    await _loadFont('MaterialIcons',
        '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  });

  String zone(Duration plus) {
    final d = DateTime.now().timeZoneOffset + plus;
    final m = d.abs().inMinutes;
    return '${d.isNegative ? '-' : '+'}${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  }

  Future<GlobalKey> card(WidgetTester t, AppTheme theme, String? z, {double width = 390, double scale = 1}) async {
    final key = GlobalKey();
    t.view.physicalSize = Size(width * 3, 400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      // Шрифт приложения: без него буква на заглушке аватарки — квадрат теста.
      theme: ThemeData(fontFamily: 'Onest'),
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 400), textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          backgroundColor: theme.bgGradient.first,
          body: RepaintBoundary(
            key: key,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.topCenter,
                child: PairTimeCard(
                  theme: theme,
                  myUid: 'me',
                  myAvatarUrl: '',
                  partnerUid: 'p1',
                  partnerAvatarUrl: '',
                  partnerName: 'Аня',
                  partnerZone: z,
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.pump();
    return key;
  }

  Future<void> shot(WidgetTester t, GlobalKey key, String name) async {
    if (Platform.environment['SHOT'] != '1') return;
    await t.runAsync(() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await b.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
      Directory('build/pair-time').createSync(recursive: true);
      File('build/pair-time/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  final ny = kPalettes.firstWhere((p) => p.index == 27);

  testWidgets('пояса разные — «Ты», «Аня» и разница', (t) async {
    final key = await card(t, buildAppTheme(ny, Brightness.light), zone(const Duration(hours: 4)));
    expect(find.text('Ты'), findsOneWidget);
    expect(find.text('Аня'), findsOneWidget);
    expect(find.text('Аня: на 4 ч позже'), findsOneWidget);
    await shot(t, key, 'card_light');
  });

  testWidgets('тёмная тема', (t) async {
    final key = await card(t, buildAppTheme(ny, Brightness.dark), zone(const Duration(hours: 4)));
    expect(find.byKey(const ValueKey('pair-time-partner')), findsOneWidget);
    await shot(t, key, 'card_dark');
  });

  testWidgets('пояс один — карточки нет', (t) async {
    await card(t, buildAppTheme(ny, Brightness.light), zone(Duration.zero));
    expect(find.text('Ты'), findsNothing);
  });

  testWidgets('320 точек, шрифт 1,3 — без переполнений', (t) async {
    await card(t, buildAppTheme(ny, Brightness.light), zone(const Duration(hours: -5, minutes: -30)), width: 320, scale: 1.3);
    expect(t.takeException(), isNull);
    expect(find.text('Аня: на 5 ч 30 мин раньше'), findsOneWidget);
  });
}
