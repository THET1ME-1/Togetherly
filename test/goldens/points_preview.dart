// Наши точки (TOG-7) — снимки для сверки с макетом, ряд «Наши точки»
// (https://claude.ai/artifact/AqjFKkUzQ6g6PbSy9h5tg5):
//
//   for n in "карта" "форма" "форма 320"; do
//     flutter test test/goldens/points_preview.dart --plain-name "$n"; done
//
// build/points/: map.png (панель с точками, Аня дома), form.png (новая
// точка), form_320.png (320, шрифт 1,3). Подложки карты на снимках нет.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:love_app/models/pair_point.dart';
import 'package:love_app/screens/live_map_screen.dart';
import 'package:love_app/screens/point_form_screen.dart';
import 'package:love_app/services/live_location_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  await (FontLoader(family)..addFont(file.readAsBytes().then(ByteData.sublistView))).load();
}

Future<void> _shot(WidgetTester t, GlobalKey key, String name) async {
  await t.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/points').createSync(recursive: true);
    File('build/points/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

const _points = [
  PairPoint(id: 'p1', groupId: 'g', authorUid: 'a', name: 'Дом', icon: 'home', lat: 47.0105, lng: 28.8638),
  PairPoint(id: 'p2', groupId: 'g', authorUid: 'a', name: 'Работа', icon: 'work', lat: 47.0260, lng: 28.8350,
      radius: 100, who: 'p1', leave: true),
  PairPoint(id: 'p3', groupId: 'g', authorUid: 'a', name: 'Учёба', icon: 'school', lat: 47.0050, lng: 28.8450,
      pinScale: 1.8),
];

void main() {
  setUpAll(() async {
    await _loadFont('Onest', 'assets/fonts/Onest.ttf');
    await _loadFont('Unbounded', 'assets/fonts/Unbounded.ttf');
    await _loadFont('MaterialIcons',
        '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocaleService.instance.setLanguage(AppLanguage.ru);
    LiveMapScreen.debugNoTiles = true;
    PointFormScreen.debugNoTiles = true;
    LiveMapScreen.debugPoints = (_) => Stream.value(_points);
    LiveMapScreen.debugPartner = (_, _) => Stream.value(LivePoint(
        lat: 47.0106, lng: 28.8639, accuracy: 10, updatedAt: DateTime.now().millisecondsSinceEpoch));
  });
  tearDown(() {
    LiveMapScreen.debugNoTiles = false;
    PointFormScreen.debugNoTiles = false;
    LiveMapScreen.debugPoints = null;
    LiveMapScreen.debugPartner = null;
  });

  Future<GlobalKey> host(WidgetTester t, Widget child, {double width = 390, double scale = 1}) async {
    final key = GlobalKey();
    t.view.physicalSize = Size(width * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
        child: RepaintBoundary(key: key, child: child),
      ),
    ));
    return key;
  }

  testWidgets('карта', (t) async {
    final key = await host(
      t,
      LiveMapScreen(
        pairId: 'g',
        partnerUid: 'p1',
        partnerName: 'Аня',
        partnerAvatarUrl: '',
        myAvatarUrl: '',
        theme: AppThemes.newYear,
        memories: const [],
        initialCenter: const LatLng(47.0105, 28.8638),
      ),
    );
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(seconds: 2));
    await _shot(t, key, 'map');
    debugPrint('ЗАМЕР точки ${t.getRect(find.byKey(const ValueKey('live-points')))}');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });

  Widget form() => const PointFormScreen(
        groupId: 'g',
        partnerUid: 'p1',
        partnerName: 'Аня',
        theme: AppThemes.newYear,
        start: LatLng(47.0105, 28.8638),
      );

  testWidgets('форма', (t) async {
    final key = await host(t, form());
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _shot(t, key, 'form');
  });

  testWidgets('форма развёрнута', (t) async {
    final key = await host(t, form());
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.byKey(const ValueKey('point-panel-handle')));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    await _shot(t, key, 'form_open');
  });

  testWidgets('форма 320', (t) async {
    final key = await host(t, form(), width: 320, scale: 1.3);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _shot(t, key, 'form_320');
  });
}
