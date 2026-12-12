import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/screens/chat/chat_camera_screen.dart';
import 'package:love_app/services/locale_service.dart';

/// Камера чата одной кнопкой. В тестах камеры нет — экран показывает отказ,
/// но кнопки и подсказка на месте.
void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  Future<void> open(WidgetTester t, {double width = 390, double scale = 1}) async {
    t.view.physicalSize = Size(width * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
        child: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => openChatCamera(ctx, maxVideo: const Duration(minutes: 10)),
              child: const Text('открыть'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('открыть'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('одна кнопка спуска и подсказка «касание — фото, удержание — видео»', (t) async {
    await open(t);
    expect(find.byKey(const ValueKey('cam-shutter')), findsOneWidget);
    expect(find.text('Касание — фото, удержание — видео'), findsOneWidget);
    expect(find.text('Фото'), findsNothing);
    expect(find.text('Видео'), findsNothing);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('крестик закрывает', (t) async {
    await open(t);
    await t.tap(find.byKey(const ValueKey('cam-close')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('cam-shutter')), findsNothing);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('320 точек, шрифт 1,3', (t) async {
    await open(t, width: 320, scale: 1.3);
    expect(t.takeException(), isNull);
    await t.pump(const Duration(seconds: 4));
  });
}
