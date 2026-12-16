import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/ailment.dart';
import 'package:love_app/models/custom_theme.dart';
import 'package:love_app/screens/home/widgets/mood_picker_dialog.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/theme/theme_scope.dart';
import 'package:love_app/widgets/home/partner_ailment_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Самочувствие на глаз: плашка партнёра (одно, два и пять состояний) в
/// «Новом годе» обеих яркостей и в розовой, плюс лист выбора с отметками.
///
/// Имя без `_test`: файл для глаз, обычный `flutter test` его не подхватывает.
/// Запуск: `flutter test test/goldens/ailment_preview.dart`, картинки в
/// `build/ailment/`.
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
    await LocaleService.instance.setLanguage(AppLanguage.ru);
    await _loadFont('Onest', ['assets/fonts/Onest.ttf']);
    await _loadFont('Unbounded', ['assets/fonts/Unbounded.ttf']);
    await _loadFont('MaterialIcons', [
      '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache'
          '/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      // Рисунки состояний — из сборки, их надо дождаться до снимка.
      for (final e in find.byType(Image).evaluate()) {
        final img = e.widget as Image;
        await precacheImage(img.image, e);
      }
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('build/ailment')..createSync(recursive: true);
      File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  const sets = {
    '1': ['fatigue'],
    '2': ['headache', 'throat'],
    '5': ['fever', 'cold', 'cough', 'throat', 'headache'],
  };

  for (final (id, b) in [(27, Brightness.light), (27, Brightness.dark), (1, Brightness.light)]) {
    testWidgets('плашка $id ${b.name}', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 640 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final t = buildAppTheme(paletteFor(id, const []), b);
      final now = DateTime(2026, 12, 16, 12);
      await tester.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'),
        child: ThemeScope(
          theme: t,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ProfileTheme.themeFor(t),
            home: Scaffold(
              backgroundColor: t.bgGradient.first,
              body: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                child: Column(
                  children: [
                    for (final (k, gender, ago) in [
                      ('1', 'female', const Duration(minutes: 20)),
                      ('2', 'male', const Duration(hours: 2)),
                      ('5', '', const Duration(days: 1)),
                    ]) ...[
                      PartnerAilmentBanner(
                        name: k == '2' ? 'Саша' : 'Аня',
                        gender: gender,
                        entries: [
                          for (final a in orderAilments(sets[k]!))
                            AilmentEntry(id: a.id, label: a.localizedLabel, emoji: a.emoji),
                        ],
                        updatedAt: now.subtract(ago),
                        now: now,
                      ),
                      const SizedBox(height: 16),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ));
      await shoot(tester, 'banner-$id-${b.name}');
    });
  }

  for (final b in Brightness.values) {
    testWidgets('лист ${b.name}', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 760 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final t = buildAppTheme(paletteFor(27, const []), b);
      await tester.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'),
        child: ThemeScope(
          theme: t,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ProfileTheme.themeFor(t),
            home: Scaffold(
              backgroundColor: Colors.black54,
              body: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  height: 700,
                  child: MoodPickerSheet(
                    scrollController: ScrollController(),
                    currentEmoji: '',
                    primary: t.primary,
                    title: LocaleService.current.ailmentTabLabel,
                    subtitle: '',
                    onSelect: (_) {},
                    onClear: null,
                    ailmentOnly: true,
                    myGender: 'female',
                    currentAilmentIds: const ['headache'],
                    onSaveAilments: (_) async {},
                    onClearAilment: () async {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ailment-chip-throat')));
      await tester.pumpAndSettle();
      await shoot(tester, 'picker-${b.name}');
    });
  }
}
