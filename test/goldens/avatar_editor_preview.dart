import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:love_app/models/user_data.dart';
import 'package:love_app/screens/avatar_editor_screen.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/avatar/avatar_widget_card.dart';

/// Редактор аватара на глаз: `flutter test test/goldens/avatar_editor_preview.dart`
/// → build/avatar/editor_*.png (четыре раздела, светлая и тёмная, 320 точек).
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
  });

  Future<void> shoot(WidgetTester t, GlobalKey key, String name) async {
    // картинки слоёв декодируются вне часов теста — даём им время и кадр
    for (var i = 0; i < 3; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.runAsync(() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 1);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('build/avatar').createSync(recursive: true);
      File('build/avatar/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  for (final w in [393.0, 320.0]) {
    for (final dark in [false, true]) {
      if (w == 320 && dark) continue;
      testWidgets('редактор ${w.round()} ${dark ? 'тёмная' : 'светлая'}', (t) async {
        final ud = UserData()..applyOwnedFeatures(const ['ava:back_b1']);
        t.view.physicalSize = Size(w * 2, 1700);
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        final theme = buildAppTheme(kPalettes[0], dark ? Brightness.dark : Brightness.light);
        final key = GlobalKey();
        await t.pumpWidget(RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: ProfileTheme.data(ProfileTheme.schemeFor(theme)),
            home: AvatarEditorScreen(userData: ud, myGender: 'female', partnerGender: 'male', groupId: 'g'),
          ),
        ));
        for (var tab = 0; tab < 4; tab++) {
          if (tab > 0) {
            await t.tap(find.byType(Tab).at(tab));
            await t.pumpAndSettle();
          }
          if (tab == 3) {
            // надеть очки и серьгу: кольцо показывает, какое двигается
            await t.tap(find.text('Очки-сердечки'));
            await t.pump(const Duration(milliseconds: 400));
            await t.tap(find.text('Серьга-кольцо'));
            await t.pump(const Duration(milliseconds: 400));
          }
          await shoot(t, key, 'editor_${w.round()}_${dark ? 'dark' : 'light'}_$tab');
        }
        // лист выбора на весь экран: аватар кружком в шапке
        await t.drag(find.byType(TabBar), const Offset(0, -700));
        await t.pumpAndSettle();
        await shoot(t, key, 'editor_${w.round()}_${dark ? 'dark' : 'light'}_full');
        await t.drag(find.byType(TabBar), const Offset(0, 700));
        await t.pumpAndSettle();
        await t.tap(find.text('На виджете'));
        await t.pump(const Duration(milliseconds: 400));
        await shoot(t, key, 'editor_${w.round()}_${dark ? 'dark' : 'light'}_widget');
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('редактор парня: мужские причёски первыми', (t) async {
    final ud = UserData();
    t.view.physicalSize = const Size(393 * 2, 1700);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final theme = buildAppTheme(kPalettes[0], Brightness.light);
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: ProfileTheme.data(ProfileTheme.schemeFor(theme)),
        home: AvatarEditorScreen(userData: ud, myGender: 'male', partnerGender: 'female', groupId: 'g'),
      ),
    ));
    expect(find.text('Мужские'), findsOneWidget);
    await shoot(t, key, 'editor_male');
    expect(t.takeException(), isNull);
  });

  testWidgets('карточка в настройках виджета', (t) async {
    final ud = UserData();
    t.view.physicalSize = const Size(393 * 2, 1200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final theme = buildAppTheme(kPalettes[0], Brightness.light);
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: ProfileTheme.data(ProfileTheme.schemeFor(theme)),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: AvatarWidgetCard(
              userData: ud,
              myGender: 'female',
              partnerGender: 'male',
              groupId: 'g',
              themeWall: const Color(0xFFFEEAF1),
              partnerWall: const Color(0xFFFFDDB4),
              onWall: (_) async {},
            ),
          ),
        ),
      ),
    ));
    await shoot(t, key, 'card');
    expect(t.takeException(), isNull);
  });
}
