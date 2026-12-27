/// Лист «Это вы входите?» — на глаз:
/// `flutter test test/goldens/login_code_preview.dart` → `build/login-code/`.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/dict_strings.dart';
import 'package:love_app/services/login_code.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/common/login_code_sheet.dart';

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      ('Onest', 'assets/fonts/Onest.ttf'),
      ('Unbounded', 'assets/fonts/Unbounded.ttf'),
    ]) {
      await (FontLoader(family)..addFont(File(path).readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  for (final (name, mode, width, scale, lang) in [
    ('light', Brightness.light, 390.0, 1.0, AppLanguage.ru),
    ('dark', Brightness.dark, 390.0, 1.0, AppLanguage.ru),
    ('320', Brightness.light, 320.0, 1.3, AppLanguage.de),
  ]) {
    testWidgets(name, (tester) async {
      await tester.runAsync(() => LocaleService.instance.setLanguage(lang));
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final cs = ProfileTheme.themeFor(buildAppTheme(kPalettes[0], mode)).colorScheme;
      await tester.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Builder(
            builder: (context) => Scaffold(
              backgroundColor: cs.surface,
              body: TextButton(
                onPressed: () => showLoginCodeSheet(context,
                    scheme: cs,
                    ask: const LoginCodeRequired(challenge: 'x', email: 'k***@mail.ru'),
                    confirm: (_, __) async => null,
                    resend: () async => null),
                child: const Text('o'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('o'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory('build/login-code')..createSync(recursive: true);
        File('${dir.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
      await tester.pumpWidget(const SizedBox());
    });
  }
}
