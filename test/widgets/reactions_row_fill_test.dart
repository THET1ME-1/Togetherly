import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/widgets/memory/reactions_row.dart';

/// Реакции на карточке воспоминания лежат прямо на фоне экрана (`surface`), а
/// чипы по умолчанию залиты фоном главной — в новогодней это один цвет, в
/// большинстве тем разница 4–9 единиц: кнопки не видно (владелец 29.11.2026:
/// «на других экранах то же самое исправь»). Экран передаёт свою подложку.
void main() {
  final theme = buildAppTheme(kPalettes[27], Brightness.light);
  const fill = Color(0xFF123456);

  Color? materialColor(WidgetTester tester) =>
      tester.widgetList<Material>(find.byType(Material)).map((m) => m.color).firstWhere((c) => c == fill, orElse: () => null);

  testWidgets('кнопка «добавить реакцию» берёт подложку экрана', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AddReactionButton(theme: theme, onPick: (_) {}, fill: fill)),
    ));
    expect(materialColor(tester), fill);
  });

  testWidgets('чужой чип реакции берёт подложку экрана, свой — по-прежнему primaryLight', (tester) async {
    Widget chip(bool mine) => MaterialApp(
          home: Scaffold(
            body: ReactionChip(
              uid: 'u', name: 'А', avatarUrl: '', reactionKey: 'heart', theme: theme, isMine: mine, fill: fill),
          ),
        );
    await tester.pumpWidget(chip(false));
    expect(materialColor(tester), fill);
    await tester.pumpWidget(chip(true));
    expect(materialColor(tester), isNull);
  });
}
