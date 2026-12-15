import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/memory/blur_after_tap.dart';

/// Обложка записи 18+ на её странице (обращение Леси, 15.12.2026): первое
/// касание снимает замок, второе должно открыть видео или снимок, а не
/// закрыть замок обратно.
void main() {
  testWidgets('первое касание раскрывает, второе уходит открывать запись', (t) async {
    var opened = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => opened++,
            child: const BlurAfterTap(child: SizedBox(width: 200, height: 200, child: ColoredBox(color: Colors.red))),
          ),
        ),
      ),
    ));
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);

    await t.tap(find.byType(BlurAfterTap));
    await t.pump();
    expect(find.byIcon(Icons.lock_rounded), findsNothing, reason: 'замок снят');
    expect(opened, 0, reason: 'раскрытие не открывает запись');

    await t.tap(find.byType(BlurAfterTap));
    await t.pump();
    expect(opened, 1, reason: 'второе касание открывает запись');
    expect(find.byIcon(Icons.lock_rounded), findsNothing, reason: 'замок не возвращается');
  });
}
