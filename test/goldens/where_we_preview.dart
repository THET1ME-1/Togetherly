// Совместная карта с местами — снимки для сверки с макетом «Б»
// (https://claude.ai/artifact/AqjFKkUzQ6g6PbSy9h5tg5):
//
//   for n in глобус "глобус 320" "карточка места" "карточка главной"; do
//     flutter test test/goldens/where_we_preview.dart --plain-name "$n"; done
//
// По одному: материки грузятся один раз на процесс, и у следующих кадров
// того же запуска их кэш остаётся в зоне времени прошлого теста — шар без
// суши.
//
// build/where-we/: globe.png (390), globe_320.png (320, шрифт 1,3),
// place.png (карточка места), home.png (карточка главной). Подложки карты на
// снимках нет: её отрисовщик в тесте выключен (`LiveMapScreen.debugNoTiles`).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/memory.dart';
import 'package:love_app/screens/home/widgets/live_map_card.dart';
import 'package:love_app/screens/live_map_screen.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  await (FontLoader(family)..addFont(file.readAsBytes().then(ByteData.sublistView))).load();
}

Memory _m(String id, double lat, double lng, {String? place, String? title, MemoryType type = MemoryType.photo}) =>
    Memory(
      id: id,
      groupId: 'g',
      authorUid: 'a',
      authorName: 'А',
      type: type,
      createdAt: DateTime(2025, 5, 14),
      latitude: lat,
      longitude: lng,
      locationName: place,
      title: title,
    );

// Как на скриншоте владельца: девять у дома, Париж, Крит, Луксор.
final _memories = [
  for (var i = 0; i < 9; i++)
    _m('home$i', 47.01 + i * .002, 28.86 + i * .002, place: 'Кишинёв', type: MemoryType.values[i % 3]),
  _m('paris', 48.8566, 2.3522, place: 'Париж', title: 'Ужин у Сены', type: MemoryType.values[1]),
  _m('crete', 35.24, 24.81, place: 'Крит', type: MemoryType.values[2]),
  _m('luxor', 25.69, 32.64, place: 'Луксор'),
];

Future<void> _shot(WidgetTester t, GlobalKey key, String name) async {
  await t.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/where-we').createSync(recursive: true);
    File('build/where-we/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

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
    LiveMapScreen.debugPartner = (_, _) => Stream.value(null);
    LiveMapScreen.debugNoTiles = true;
    LiveMapCard.debugMemories = (_) => Stream.value(_memories);
  });
  tearDown(() {
    LiveMapScreen.debugPartner = null;
    LiveMapScreen.debugNoTiles = false;
    LiveMapCard.debugMemories = null;
  });

  Future<GlobalKey> screen(WidgetTester t, {double width = 390, double scale = 1}) async {
    final key = GlobalKey();
    t.view.physicalSize = Size(width * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
        child: RepaintBoundary(
          key: key,
          child: LiveMapScreen(
            pairId: 'g',
            partnerUid: 'p1',
            partnerName: 'Аня',
            partnerAvatarUrl: '',
            myAvatarUrl: '',
            theme: AppThemes.newYear,
            memories: _memories,
            onOpenMemory: (_) {},
          ),
        ),
      ),
    ));
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(seconds: 2));
    return key;
  }

  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  testWidgets('глобус', (t) async {
    final key = await screen(t);
    await _shot(t, key, 'globe');
    // Замер для сверки с макетом: правые края итога и строки партнёра.
    debugPrint('ЗАМЕР итог ${t.getRect(find.text('12 мест · 4 страны'))} '
        'строка ${t.getRect(find.byKey(const ValueKey('live-not-sharing')))}');
    await finish(t);
  });

  testWidgets('глобус 320, шрифт 1,3', (t) async {
    final key = await screen(t, width: 320, scale: 1.3);
    await _shot(t, key, 'globe_320');
    await finish(t);
  });

  testWidgets('карточка места', (t) async {
    final key = await screen(t);
    await t.tap(find.text('Париж'));
    // Панель сжимается до карточки за несколько кадров.
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    await _shot(t, key, 'place');
    await finish(t);
  });

  testWidgets('карточка главной', (t) async {
    final key = GlobalKey();
    t.view.physicalSize = const Size(390 * 3, 480 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      // Тема приложения, как на главной: кнопки и плитки её цветами и шрифтом.
      theme: ProfileTheme.data(ProfileTheme.schemeFor(AppThemes.newYear)),
      home: Scaffold(
        backgroundColor: const Color(0xFFFCF0EF),
        body: Align(
          alignment: Alignment.topCenter,
          child: RepaintBoundary(
            key: key,
            child: Container(
              color: const Color(0xFFFCF0EF),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: LiveMapCard(
                pairId: 'g',
                partnerUid: '',
                partnerName: 'Аня',
                partnerAvatarUrl: '',
                theme: AppThemes.newYear,
              ),
            ),
          ),
        ),
      ),
    ));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await _shot(t, key, 'home');
    await t.pumpWidget(const SizedBox());
  });
}
