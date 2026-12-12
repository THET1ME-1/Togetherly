import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/together_milestones.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/widget_color.dart';
import 'package:love_app/services/widget_theme_sync.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/widgets/together_track_card.dart';
import 'package:love_app/widgets/widget_color_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Цвет виджетов на глаз: блок выбора и «Вместе» в каждом цвете.
///
///     flutter test test/goldens/widget_color_preview.dart → build/widget-color/
void main() {
  setUpAll(() async {
    for (final family in ['Onest', 'Unbounded']) {
      final loader = FontLoader(family);
      for (final f in Directory('assets/fonts').listSync().whereType<File>()) {
        if (!f.path.toLowerCase().contains(family.toLowerCase())) continue;
        loader.addFont(f.readAsBytes().then((b) => b.buffer.asByteData()));
      }
      await loader.load();
    }
  });

  testWidgets('цвет виджетов', (tester) async {
    SharedPreferences.setMockInitialValues({});
    LocaleService.instance.setLanguage(AppLanguage.ru);
    final out = Directory('build/widget-color')..createSync(recursive: true);
    final newYear = kPalettes.firstWhere((p) => p.index == 27);

    for (final b in [Brightness.light, Brightness.dark]) {
      final base = buildAppTheme(newYear, b).scheme!;
      for (final c in <Color?>[null, ...kWidgetColors, const Color(0xFF7FD3C8)]) {
        await WidgetColor.instance.set(c);
        final roles = WidgetThemeSync.rolesOf(WidgetColor.instance.apply(base));
        final track = milestoneTrack(start: DateTime(2024, 11, 18), today: DateTime(2026, 12, 12));
        final s = LocaleService.current;
        final labels = trackLabels(track, s, s.dayLogDate);
        final key = GlobalKey();
        await tester.pumpWidget(MediaQuery(
          data: const MediaQueryData(),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(colorScheme: base),
            home: Scaffold(
              backgroundColor: base.surface,
              body: Center(
                child: RepaintBoundary(
                  key: key,
                  child: Container(
                    width: 380,
                    color: base.surface,
                    padding: const EdgeInsets.all(16),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      WidgetColorPicker(scheme: base, onChanged: (_) {}),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: 338,
                        height: 158,
                        child: TogetherTrackCard(
                          size: TogetherCardSize.medium,
                          days: track.days,
                          daysLabel: s.tgDaysTogetherCaption(track.days),
                          percent: track.percent,
                          roles: roles,
                          startDate: 'С ${s.dayLogDate(DateTime(2024, 11, 18))} 2024',
                          names: 'АНЯ + САША',
                          previousTitle: labels.previousTitle,
                          previousSub: labels.previousSub,
                          todayTitle: labels.todayTitle,
                          todaySub: labels.todaySub,
                          nextTitle: labels.nextTitle,
                          nextSub: labels.nextSub,
                          anniversaryTitle: labels.anniversaryTitle,
                          anniversarySub: labels.anniversarySub,
                          myAvatar: CircleAvatar(backgroundColor: roles['avatarMine']),
                          partnerAvatar: CircleAvatar(backgroundColor: roles['avatarPartner']),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 100));
        final name = '${b.name}_${c == null ? 'theme' : (c.toARGB32() & 0xFFFFFF).toRadixString(16)}';
        await tester.runAsync(() async {
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('${out.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        });
      }
    }
  });
}
