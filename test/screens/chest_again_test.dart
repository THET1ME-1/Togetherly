import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/screens/chest_screen.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Виджет «Карта дня» и уведомление «партнёр гадает» при уже открытом столе
/// (эмулятор, 27.12.2026): главная клала второй экран поверх первого, стол у
/// приложения один, и карта не открывалась.
void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.path,
    );
    SharedPreferences.setMockInitialValues({'chest_sound': false});
  });

  testWidgets('открытый экран берётся снова, а то, что над ним, закрывается', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = buildAppTheme(kPalettes.first, Brightness.light), nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, theme: ProfileTheme.data(t.scheme!), home: const Text('главная')));
    expect(ChestScreen.again('g', table: true, card: true), isFalse, reason: 'экрана ещё нет — открывать новый');

    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => ChestScreen(theme: t, groupId: 'g', debugSeasons: const [])));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('поверх'))));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('поверх'), findsOneWidget);

    expect(ChestScreen.again('другая', table: true, card: true), isFalse, reason: 'стол другой пары не трогаем');
    expect(ChestScreen.again('g', table: true, card: true), isTrue);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('поверх'), findsNothing);
    expect(find.byType(ChestScreen), findsOneWidget);

    nav.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(ChestScreen.again('g', table: true, card: true), isFalse, reason: 'экран закрыт');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  test('главная не кладёт второй экран сундука', () {
    final src = File('lib/screens/home_screen.dart').readAsStringSync();
    final at = src.indexOf("case 'chest' || 'fortune' when paired:");
    expect(src.substring(at, at + 260), contains('ChestScreen.again('));
  });
}
