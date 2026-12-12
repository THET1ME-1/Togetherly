import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/chat/send_mic_button.dart';

/// Кнопка записи по варианту «А. Одна капсула»: круг 44 цвета темы внутри
/// капсулы, микрофон — стрелка с первой буквой. Во время записи вокруг —
/// мягкое кольцо. В покое не движется ничего: вечная анимация гоняла бы
/// экран на 120 кадрах (правило проекта).
void main() {
  Widget button({bool hasText = false}) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SendMicButton(
              hasText: hasText,
              editing: false,
              primary: Colors.pink,
              onPrimary: Colors.white,
              idleBackground: Colors.grey,
              idleForeground: Colors.black,
              onSend: () {},
              onRecordStart: () {},
              onRecordGesture: (_) {},
              onRecordEnd: ({required cancelled, required locked}) {},
            ),
          ),
        ),
      );

  testWidgets('круг 44 цвета темы, и с текстом, и без', (tester) async {
    await tester.pumpWidget(button());
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const ValueKey('send-mic-circle'))), const Size(44, 44));
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);

    await tester.pumpWidget(button(hasText: true));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('send-mic-circle'))), const Size(44, 44));
  });

  testWidgets('в покое кадры не идут', (tester) async {
    await tester.pumpWidget(button());
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('под пальцем — кольцо вокруг, отпустил — кольцо ушло',
      (tester) async {
    await tester.pumpWidget(button());
    await tester.pumpAndSettle();
    double halo() =>
        tester.widget<AnimatedScale>(find.byKey(const ValueKey('send-mic-halo'))).scale;
    expect(halo(), 0);
    final g = await tester.startGesture(tester.getCenter(find.byType(SendMicButton)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(halo(), greaterThan(1));
    await g.up();
    await tester.pumpAndSettle();
    expect(halo(), 0);
  });
}
