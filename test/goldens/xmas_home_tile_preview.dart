import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/xmas_tree.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/xmas_tree_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/xmas/tree_home_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Плитка «Ёлка» главной с инеем — на глаз, рядом с макетом
/// https://claude.ai/artifact/BNbP3oj7rYSXAWAfiRS3h9 (вариант «А. Иней»).
/// В общий прогон не входит: `flutter test test/goldens/xmas_home_tile_preview.dart`,
/// снимки в `build/xmas-tile/`: `tile_<экран>_<состояние>_<тема>.png` на теме 0
/// и `pal_<номер>_<тема>.png` на каждой палитре (названия — `palettes.json`).
Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    loader.addFont(Future.value(File(path).readAsBytesSync().buffer.asByteData()));
  }
  await loader.load();
}

const _two = [TreeToy(id: '1', toy: 'red', x: 50, y: 60, author: 'him'), TreeToy(id: '2', toy: 'red', x: 40, y: 50, author: 'me')];

/// Снять ряд главной (половина Ту пустая, справа ёлка) в файл [name].
Future<void> _shoot(
  WidgetTester tester, {
  required double phone,
  required List<TreeToy> toys,
  required bool fresh,
  required Palette palette,
  required Brightness brightness,
  required String name,
}) async {
  XmasTreeService.instance.debugSet(
    group: 'g',
    season: 2026,
    me: 'me',
    state: TreeState(toys: toys),
    seenAt: fresh ? null : DateTime(2100),
  );
  await tester.binding.setSurfaceSize(Size(phone, 200));
  final theme = ProfileTheme.themeFor(buildAppTheme(palette, brightness));
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: MediaQueryData(size: Size(phone, 200), devicePixelRatio: 3),
        child: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: theme.colorScheme.surface,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 116,
                          decoration: BoxDecoration(color: theme.colorScheme.secondaryContainer, borderRadius: BorderRadius.circular(24)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TreeHomeTile(groupId: 'g', season: 2026, myUid: 'me', partnerName: 'Дима', onOpen: () {}),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  // края слоёв ёлки меряются асинхронно, потом кадр картинками
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final img = await b.toImage(pixelRatio: 3);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    File('build/xmas-tile/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    await _loadFont('Onest', ['assets/fonts/Onest.ttf']);
    await _loadFont('Unbounded', ['assets/fonts/Unbounded.ttf']);
    await _loadFont('MaterialIcons', [
      '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache'
          '/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLanguage(AppLanguage.ru);
    Directory('build/xmas-tile').createSync(recursive: true);
  });

  testWidgets('плитка ёлки с инеем', (tester) async {
    // на 400 точках плитка ровно 171, как в макете: сверка один к одному
    for (final phone in const [320.0, 360.0, 390.0, 400.0, 412.0]) {
      for (final (state, toys, fresh) in [('two', _two, false), ('empty', const <TreeToy>[], false), ('fresh', _two, true)]) {
        for (final br in Brightness.values) {
          await _shoot(
            tester,
            phone: phone,
            toys: toys,
            fresh: fresh,
            palette: kPalettes[0],
            brightness: br,
            name: 'tile_${phone.toInt()}_${state}_${br.name}',
          );
        }
      }
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('иней на всех палитрах', (tester) async {
    final names = <String>[];
    for (var i = 0; i < kPalettes.length; i++) {
      names.add(kPalettes[i].name);
      for (final br in Brightness.values) {
        await _shoot(tester, phone: 400, toys: _two, fresh: false, palette: kPalettes[i], brightness: br, name: 'pal_${i}_${br.name}');
      }
    }
    File('build/xmas-tile/palettes.json').writeAsStringSync(jsonEncode(names));
    await tester.binding.setSurfaceSize(null);
  });
}
