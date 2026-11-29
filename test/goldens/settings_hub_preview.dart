import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/custom_theme.dart';
import 'package:love_app/screens/settings_screen.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Главный экран настроек и экраны разделов — на глаз, розовая тема.
///
/// Имя без `_test`: файл для глаз, обычный `flutter test` его не подхватывает.
/// Запуск: `flutter test test/goldens/settings_hub_preview.dart`, картинки в
/// `build/settings-hub/` (main-<тема>-<яркость>, look, home, data, about,
/// account).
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

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('shot')));
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('build/settings-hub')..createSync(recursive: true);
      File('${dir.path}/$name.png')
          .writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  // Розовая — разделы целиком; «Новый год» (27) — главная в обеих яркостях:
  // схема та же, что у профиля (`ProfileTheme.schemeFor` темы человека).
  for (final (id, b) in [
    (1, Brightness.light),
    (1, Brightness.dark),
    (27, Brightness.light),
    (27, Brightness.dark),
  ]) {
    testWidgets('настройки $id ${b.name}', (tester) async {
      tester.view.physicalSize = const Size(393 * 2, 1700 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final cs = ProfileTheme.schemeFor(
          buildAppTheme(paletteFor(id, const []), b));

      await tester.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: SettingsScreen(
            scheme: cs,
            accountEmail: 'sasha@example.com',
            onAppearance: () {},
            onNotifications: () {},
            onLanguage: () {},
            onCoinShop: () {},
            onPrivacyPolicy: () {},
            onExport: () {},
            onResetMissYou: () {},
            onTerms: () {},
            onSupport: () {},
            onOfficial: () {},
            onDrawTools: () {},
            onTelegramChannel: () {},
            onBugBot: () {},
            onHelp: () {},
            onFeedback: () {},
            onChangeEmail: () {},
            onAbout: () {},
            onChangePassword: () {},
            onLogout: () {},
            onDeleteAccount: () {},
            sideActionIsArrow: true,
            onToggleSideAction: () {},
            appVersion: 'Togetherly 1.45.0',
            cycleAvailable: true,
            onCycleSharedChanged: (_) {},
            onExportMyData: () {},
            mascotSleepAvailable: true,
            onMascotSleep: () {},
            appIconId: 'default',
            onAppIcon: () {},
            onPhoneCalendar: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await shoot(tester, 'main-$id-${b.name}');
      if (id != 1 || b == Brightness.dark) return;

      for (final k in ['look', 'home', 'data', 'about', 'account']) {
        await tester.tap(find.byKey(ValueKey('settings-$k')));
        await tester.pumpAndSettle();
        await shoot(tester, k);
        Navigator.of(tester.element(find.byType(SettingsPage).last)).pop();
        await tester.pumpAndSettle();
      }
    });
  }
}
