import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/widgets/common/guide_hint.dart';

/// Обращение 709 (07.12.2026): подсказка, которая при появлении частично
/// вылезала за край экрана, после прокрутки к ней оставалась обрезанной так
/// же, как её обрезал край («Это я, Ту!..» без последних слов, у «Нажмите
/// карандаш…» срезана первая строка). Слой подсказки — Stack во весь экран,
/// и он обрезал всё, что выходило за его края; прокрутка сдвигает слой целиком
/// вместе с уже обрезанным пузырём, и недостающее не появлялось никогда.
void main() {
  testWidgets('слой подсказки не обрезает пузырь у края экрана', (tester) async {
    final target = GlobalKey();
    final theme = buildAppTheme(kPalettes[3], Brightness.light);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(
          children: [
            const SizedBox(height: 300),
            Center(child: SizedBox(key: target, width: 60, height: 60)),
            const SizedBox(height: 1200),
          ],
        ),
      ),
    ));

    showGuideHint(
      tester.element(find.byKey(target)),
      targetKey: target,
      text: 'Подсказка',
      gotIt: 'Понятно',
      theme: theme,
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final layers = find.ancestor(of: find.text('Подсказка'), matching: find.byType(Stack));
    expect(layers, findsWidgets);
    for (final s in tester.widgetList<Stack>(layers)) {
      if (s.fit == StackFit.loose && s.children.length >= 3) {
        expect(s.clipBehavior, Clip.none, reason: 'слой подсказки режет пузырь по краю экрана');
      }
    }

    await tester.tap(find.text('Понятно'));
    await tester.pump(const Duration(milliseconds: 200));
  });
}
