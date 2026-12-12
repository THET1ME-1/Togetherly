import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/screens/expandable_timer_card.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/timer_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/widgets/home/pair_clocks.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  await (FontLoader(family)..addFont(file.readAsBytes().then(ByteData.sublistView))).load();
}

/// Часы пары над кругом таймера (12.12.2026): «Моё 16:52», «Партнёра 20:52»
/// слева от карандаша, только когда пояса разные.
void main() {
  final theme = buildAppTheme(kPalettes[0], Brightness.light);
  final timers = TimerService();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'app_language': 'ru'});
    await LocaleService.instance.init();
    await _loadFont('Onest', 'assets/fonts/Onest.ttf');
    await _loadFont('MaterialIcons',
        '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    await timers.addTimer(
      title: 'Вместе',
      startDate: DateTime.now().subtract(const Duration(days: 447)),
      emoji: '❤️',
      isDefault: true,
    );
  });

  // Пояс, отличный от пояса машины тестов на 4 часа.
  String otherZone() {
    final off = DateTime.now().timeZoneOffset + const Duration(hours: 4);
    final sign = off.isNegative ? '-' : '+';
    final m = off.abs().inMinutes;
    return '$sign${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  }

  String sameZone() {
    final off = DateTime.now().timeZoneOffset;
    final sign = off.isNegative ? '-' : '+';
    final m = off.abs().inMinutes;
    return '$sign${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  }

  Future<GlobalKey> pump(WidgetTester t, String? zone, {double width = 390, double scale = 1}) async {
    final key = GlobalKey();
    t.view.physicalSize = Size(width * 3, 700 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 700), textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          backgroundColor: theme.surfaceMuted,
          body: RepaintBoundary(
            key: key,
            child: Padding(
              padding: const EdgeInsets.only(top: 40),
              child: ExpandableTimerCard(
                theme: theme,
                timerService: timers,
                myAvatarUrl: '',
                partnerAvatarUrl: '',
                isPaired: true,
                partnerZone: ValueNotifier(zone),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 100));
    return key;
  }

  testWidgets('пояса разные — «Моё» и «Партнёра» слева от карандаша', (t) async {
    final key = await pump(t, otherZone());
    expect(find.text('Моё'), findsOneWidget);
    expect(find.text('Партнёра'), findsOneWidget);
    final clocks = t.getRect(find.byType(PairClocks));
    final pencil = t.getRect(find.byIcon(Icons.edit_rounded));
    expect(clocks.right, lessThan(pencil.left));
    expect((clocks.center.dy - pencil.center.dy).abs(), lessThan(24));
    if (!kIsWeb && Platform.environment['SHOT'] == '1') {
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        Directory('build/pair-clocks').createSync(recursive: true);
        File('build/pair-clocks/card.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  });

  testWidgets('пояс один — часов нет', (t) async {
    await pump(t, sameZone());
    expect(find.byType(PairClocks), findsNothing);
  });

  testWidgets('пояса партнёра нет — часов нет', (t) async {
    await pump(t, null);
    expect(find.byType(PairClocks), findsNothing);
  });

  testWidgets('320 точек, шрифт 1,3 — не наезжают на кнопки и не переполняются', (t) async {
    await pump(t, otherZone(), width: 320, scale: 1.3);
    expect(t.takeException(), isNull);
    final clocks = t.getRect(find.byType(PairClocks));
    final pencil = t.getRect(find.byIcon(Icons.edit_rounded));
    expect(clocks.right, lessThan(pencil.left));
  });
}
