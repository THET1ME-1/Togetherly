import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/hint_queue.dart';
import 'package:love_app/services/newcomer.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Окно «Разрешить уведомления» главная зовёт, когда подсказки кончились:
/// иначе оно легло бы поверх облачка Ту (01.12.2026).
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HintQueue.instance.reset();
  });
  tearDown(() {
    HintQueue.instance.reset();
    HintQueue.instance.waitCalm = null;
    Newcomer.debugCreated = null;
  });

  test('пустая очередь — свободна сразу', () async {
    await HintQueue.instance.whenIdle().timeout(const Duration(seconds: 1));
  });

  testWidgets('очередь свободна только после последней подсказки', (tester) async {
    Newcomer.debugCreated = () => DateTime.now();
    // подсказка не дождётся спокойствия и уйдёт без показа
    HintQueue.instance.waitCalm = (_) async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return false;
    };
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    HintQueue.instance.enqueue(
      context: ctx,
      key: 'idle_probe',
      targetKey: GlobalKey(),
      text: 'т',
      gotIt: 'ок',
      icon: Icons.star,
      theme: buildAppTheme(kPalettes[0], Brightness.light),
    );
    var idle = false;
    HintQueue.instance.whenIdle().then((_) => idle = true);
    await tester.pump(const Duration(milliseconds: 50));
    expect(idle, isFalse);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(idle, isTrue);
  });
}
