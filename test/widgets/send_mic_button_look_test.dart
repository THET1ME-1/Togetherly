import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/chat/send_mic_button.dart';
import 'package:love_app/widgets/chat/composer/chat_composer_bar.dart';
import 'package:love_app/widgets/chat/note_shape_view.dart';
import 'package:love_app/widgets/chat/note_shapes.dart';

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

  testWidgets('в блоке с мордочкой: слева малый угол, под пальцем — круг', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SendMicButton(
            hasText: false,
            editing: false,
            joined: true,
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
    ));
    await tester.pumpAndSettle();
    BorderRadius radius() => (tester
            .widget<Container>(find.descendant(
                of: find.byKey(const ValueKey('send-mic-circle')), matching: find.byType(Container)).first)
            .decoration as BoxDecoration)
        .borderRadius! as BorderRadius;
    expect(radius().topLeft.x, kComposerSplitInner);
    expect(radius().topRight.x, 22);
    final g = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('send-mic-circle'))));
    await tester.pumpAndSettle();
    expect(radius().topLeft.x, 22);
    await g.up();
    await tester.pumpAndSettle();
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

  // Владелец 15.12.2026: в режиме кружка на кнопке был просто круг, а не
  // камера. Значок — контур формы с камерой внутри, не сплошная фигура.
  testWidgets('режим кружка: на кнопке камера в контуре формы', (tester) async {
    for (final shape in kNoteShapes) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SendMicButton(
              hasText: false,
              editing: false,
              noteMode: true,
              noteShape: shape,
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
      ));
      await tester.pumpAndSettle();
      expect(find.byType(NoteModeGlyph), findsOneWidget, reason: shape.id);
      expect(find.byType(NoteShapeGlyph), findsNothing, reason: shape.id);
      expect(find.byIcon(Icons.videocam_rounded), findsOneWidget, reason: shape.id);
    }
  });
}
