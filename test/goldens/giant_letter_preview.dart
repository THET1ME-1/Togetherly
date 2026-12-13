import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/giant_tree.dart';
import 'package:love_app/screens/giant/giant_letter_screen.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/giant/giant_emotions_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Конверт победителя «Одной ёлки» и лист выбора эмоции — на глаз, по кадрам
/// анимации. Имя без `_test`: обычный прогон его не берёт.
/// Запуск: `flutter test test/goldens/giant_letter_preview.dart`, картинки в
/// `build/giant/`.
Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  var any = false;
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) continue;
    loader.addFont(file.readAsBytes().then(ByteData.sublistView));
    any = true;
  }
  if (any) await loader.load();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await _loadFont('Onest', ['assets/fonts/Onest.ttf']);
    await _loadFont('Unbounded', ['assets/fonts/Unbounded.ttf']);
    await LocaleService.instance.setLanguage(AppLanguage.ru);
  });

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('build/giant')..createSync(recursive: true);
      File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  final me = GiantTreeMe(
    uid: 'me',
    place: 2,
    tier: 'forever',
    picks: const {'her': 'grr'},
    pickUntilMs: DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch,
    names: 'Аня и Саша',
  );

  testWidgets('конверт по кадрам', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: const ValueKey('shot'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Builder(
          builder: (context) => Scaffold(
            backgroundColor: const Color(0xFFFFE9EE),
            body: Center(child: TextButton(onPressed: () => showGiantLetter(context, me: me), child: const Text('открыть'))),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('открыть'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await shoot(tester, '0_влетает');
    await tester.pump(const Duration(milliseconds: 700));
    await shoot(tester, '1_ждёт');
    await tester.tap(find.byKey(const Key('giant-seal')));
    var at = 0;
    for (final (ms, name) in [(250, '2_печать'), (800, '3_клапан'), (1500, '4_изнанка'), (2300, '5_письмо_выезжает'), (3100, '6_в_руки'), (4300, '7_разворот'), (5200, '8_билет'), (6400, '9_готово')]) {
      while (at < ms) {
        await tester.pump(const Duration(milliseconds: 50));
        at += 50;
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      await shoot(tester, name);
    }
  });

  testWidgets('лист выбора эмоции', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: const ValueKey('shot'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: const Color(0xFFE2336E), fontFamily: 'Onest'),
        home: Scaffold(
          body: SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: GiantEmotionsSheet(
                me: me,
                pairId: 'p',
                art: (k) => Image.memory(File('/tmp/claude-1000/s/876504973070/scratchpad/emo_still/$k.png').readAsBytesSync()),
              ),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
    }
    await shoot(tester, '10_лист_эмоций');
  });
}
