import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/screens/tu_wardrobe_screen.dart';
import 'package:love_app/services/catalog_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/tu_wear_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Вкладка «Мои вещи» гардероба Ту: на узком экране с крупным шрифтом и как
/// есть. Кадры — `SHOT=1` → `build/wardrobe/`.
void main() {
  final page = GlobalKey();

  Map<String, dynamic> row(String key, String name, String cat, {String src = 'coins', int price = 100, int sort = 1}) => {
    'id': 'wear_$key',
    'kind': 'wear',
    'name_ru': name,
    'name_en': name,
    'price': price,
    'sort': sort,
    'data': {'key': key, 'cat': cat, 'src': src},
  };

  setUp(() async {
    SharedPreferences.setMockInitialValues({'app_language': 'ru'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('yandex_mobileads'),
      (_) async => null,
    );
    await LocaleService.instance.setLanguage(AppLanguage.ru);
    await TuWearService.instance.setOwned(['hoodie', 'raincoat', 'round', 'ushanka']);
    CatalogService.instance.debugApply([
      row('hoodie', 'Худи', 'outfit', sort: 1),
      row('breton', 'Тельняшка', 'outfit', sort: 2),
      row('raincoat', 'Дождевик', 'outfit', sort: 3),
      row('cardigan', 'Кардиган', 'outfit', sort: 4),
      row('round', 'Круглые очки', 'glasses'),
      row('scarf', 'Шарф', 'neck'),
      row('ushanka', 'Ушанка', 'top'),
      row('bee', 'Пчёлка', 'pet'),
    ]);
  });

  Future<void> open(WidgetTester tester, Size size, {double text = 1}) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorSchemeSeed: const Color(0xFFFF8A96), fontFamily: 'Onest'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: RepaintBoundary(key: page, child: child),
        ),
        home: const TuWardrobeScreen(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (Platform.environment['SHOT'] != '1') return;
    await tester.runAsync(() async {
      final image = await (page.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/wardrobe/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<void> toMine(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Мои вещи'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Мои вещи'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  testWidgets('в «Моих вещах» всё своё сразу, чужого нет', (tester) async {
    await open(tester, const Size(390, 844));
    // Открывается, как и раньше, на первом разделе.
    expect(find.text('Тельняшка'), findsOneWidget);
    await toMine(tester);
    expect(find.text('Худи'), findsOneWidget);
    expect(find.text('Дождевик'), findsOneWidget);
    expect(find.text('Круглые очки'), findsOneWidget);
    expect(find.text('Тельняшка'), findsNothing);
    expect(find.text('За монеты'), findsNothing);
    await tester.tap(find.text('Худи'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(TuWearService.instance.outfit['outfit'], 'hoodie');
    expect(find.text('Надето'), findsOneWidget);
    await shot(tester, 'мои');
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('узкий экран и крупный шрифт без переполнений', (tester) async {
    await open(tester, const Size(320, 640), text: 1.3);
    await toMine(tester);
    expect(tester.takeException(), isNull);
    await shot(tester, 'мои-320');
  });
}
