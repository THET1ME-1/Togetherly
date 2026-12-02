import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/dict_strings.dart';
import 'package:love_app/models/custom_theme.dart';
import 'package:love_app/screens/settings_screen.dart';
import 'package:love_app/services/offline/storage_usage.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/settings/storage_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Экран «Память телефона» — на глаз: розовая и «Новый год», обе яркости,
/// плюс лист подтверждения.
///
/// Имя без `_test`: файл для глаз, обычный `flutter test` его не подхватывает.
/// Запуск: `flutter test test/goldens/storage_preview.dart`, картинки в
/// `build/storage/`.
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
    await _loadFont('MaterialIcons', [
      '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache'
          '/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  setUp(() {
    final sizes = {
      StorageBucket.pictures: 1288490188,
      StorageBucket.media: 86 * 1024 * 1024,
    };
    StorageUsage.instance = StorageUsage(
      measureBucket: (bucket) async => sizes[bucket]!,
      clearBucket: (bucket) async => sizes[bucket] = 0,
    );
  });

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('shot')));
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('build/storage')..createSync(recursive: true);
      File('${dir.path}/$name.png')
          .writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  for (final (id, b) in [
    (1, Brightness.light),
    (1, Brightness.dark),
    (27, Brightness.light),
    (27, Brightness.dark),
  ]) {
    testWidgets('память $id ${b.name}', (tester) async {
      tester.view.physicalSize = const Size(393 * 2, 852 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final cs =
          ProfileTheme.schemeFor(buildAppTheme(paletteFor(id, const []), b));

      await tester.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: SettingsPage(
            scheme: cs,
            title: trKey('mem.title'),
            children: const [StorageSettingsBody()],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await shoot(tester, 'storage-$id-${b.name}');

      if (id == 1 && b == Brightness.light) {
        await tester.tap(find.text(trKey('mem.pictures')));
        await tester.pumpAndSettle();
        await shoot(tester, 'confirm');
        await tester.tap(find.text(trKey('mem.clear')));
        await tester.pumpAndSettle();
        await shoot(tester, 'cleared');
      }
    });
  }
}
