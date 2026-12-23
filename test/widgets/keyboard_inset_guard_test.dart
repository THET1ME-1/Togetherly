import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/common/keyboard_inset_guard.dart';

/// Обращение 792: свернул приложение с открытой клавиатурой, посмотрел ютуб в
/// окошке, вернулся — нижняя половина экрана пустая и не нажимается.
void main() {
  bool? visible;

  Future<void> pump(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(400, 800);
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        keyboardChannel, (call) async => visible);
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(keyboardChannel, null));
    await t.pumpWidget(MaterialApp(
      builder: (_, child) => KeyboardInsetGuard(child: child!),
      home: const Scaffold(
        body: Column(children: [
          TextField(),
          Expanded(child: SizedBox.expand(key: ValueKey('body'))),
        ]),
      ),
    ));
  }

  double bottom(WidgetTester t) =>
      t.getBottomLeft(find.byKey(const ValueKey('body'))).dy;

  Future<void> comeBack(WidgetTester t) async {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump(const Duration(seconds: 2));
    await t.pump();
  }

  void keyboard(WidgetTester t, double h) =>
      t.view.viewInsets = FakeViewPadding(bottom: h);

  testWidgets('застрявшее место под клавиатуру после возврата убирается',
      (t) async {
    visible = false;
    await pump(t);
    keyboard(t, 340);
    await t.pump();
    expect(bottom(t), 460);
    await comeBack(t);
    expect(bottom(t), 800);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('открытую клавиатуру не трогает', (t) async {
    visible = true;
    await pump(t);
    keyboard(t, 340);
    await comeBack(t);
    expect(bottom(t), 460);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('клавиатуру открыли снова той же высоты — место возвращается',
      (t) async {
    visible = false;
    await pump(t);
    keyboard(t, 340);
    await comeBack(t);
    expect(bottom(t), 800);
    visible = true;
    await t.tap(find.byType(TextField));
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(bottom(t), 460);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('система прислала новую высоту — верим ей', (t) async {
    visible = false;
    await pump(t);
    keyboard(t, 340);
    await comeBack(t);
    visible = true;
    keyboard(t, 300);
    await t.pump();
    expect(bottom(t), 500);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('высота ушла и вернулась прежней — это новая клавиатура',
      (t) async {
    visible = false;
    await pump(t);
    keyboard(t, 340);
    await comeBack(t);
    keyboard(t, 0);
    await t.pump();
    keyboard(t, 340);
    await t.pump();
    expect(bottom(t), 460);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('канал не ответил — всё как было', (t) async {
    visible = null;
    await pump(t);
    keyboard(t, 340);
    await comeBack(t);
    expect(bottom(t), 460);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
