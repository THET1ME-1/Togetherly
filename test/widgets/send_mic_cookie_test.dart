import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/chat/composer/cookie_shape.dart';
import 'package:love_app/widgets/chat/send_mic_button.dart';

/// Кнопка записи по направлению «Б. Печенька»: в покое — печенька, с первой
/// буквой плавно скругляется в круг отправки. В покое не крутится ничего:
/// вечная анимация гоняла бы экран на 120 кадрах (правило проекта).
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

  double cookieOf(WidgetTester tester) =>
      tester.widget<CookieShape>(find.byType(CookieShape)).cookie;

  testWidgets('в покое печенька 52, с текстом — круг', (tester) async {
    await tester.pumpWidget(button());
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(CookieShape)), const Size(52, 52));
    expect(cookieOf(tester), 1);

    await tester.pumpWidget(button(hasText: true));
    await tester.pump(const Duration(milliseconds: 120));
    final mid = cookieOf(tester);
    expect(mid, inExclusiveRange(0, 1), reason: 'форма перетекает, а не прыгает');
    await tester.pumpAndSettle();
    expect(cookieOf(tester), 0);
  });

  testWidgets('в покое кадры не идут', (tester) async {
    await tester.pumpWidget(button());
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  test('путь печеньки и круга вписан в размер', () {
    final cookie = cookiePath(const Size(52, 52), 1, 0);
    final circle = cookiePath(const Size(52, 52), 0, 0);
    for (final p in [cookie, circle]) {
      final b = p.getBounds();
      expect(b.left, greaterThanOrEqualTo(-0.5));
      expect(b.top, greaterThanOrEqualTo(-0.5));
      expect(b.right, lessThanOrEqualTo(52.5));
      expect(b.bottom, lessThanOrEqualTo(52.5));
    }
    // Круг заполняет квадрат почти целиком.
    expect(circle.getBounds().width, closeTo(52, 1));
  });
}
