import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/chat/sticker_fx/sticker_anchor.dart';

void main() {
  const feed = Rect.fromLTWH(0, 100, 400, 700);
  Rect at(double top) => Rect.fromLTWH(240, top, 150, 150);

  test('лента доехала, пока эффект готовился, — эффект встаёт на стикер', () {
    // Снимок владельца: стикер мерили под полем ввода, а стоит он на ряд выше.
    final a = StickerAnchor(at(780), 1000);
    expect(a.settle(at(600), 1180), -180);
    // Дальше листают пальцем: эффект едет за стикером.
    expect(a.shift(1180), -180);
    expect(a.shift(1150), -150);
    expect(a.shift(1200), -200);
  });

  test('ничего не двигалось — сдвига нет', () {
    final a = StickerAnchor(at(400), 50);
    expect(a.settle(at(400), 50), 0);
    expect(a.shift(50), 0);
  });

  testWidgets('ждёт, пока лента встанет и стикер войдёт в неё целиком', (tester) async {
    var top = 780.0;
    bool? done;
    stickerSettled(sticker: () => at(top), feed: () => feed).then((v) => done = v);
    // Стоит, но наполовину под полем ввода: рано.
    await tester.pump(const Duration(milliseconds: 500));
    expect(done, isNull);
    for (var i = 0; i < 6; i++) {
      top -= 30;
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done, isNull, reason: 'лента ещё едет');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(done, isTrue);
  });

  testWidgets('стикер так и не показался — сам не играет', (tester) async {
    bool? done;
    stickerSettled(sticker: () => at(900), feed: () => feed).then((v) => done = v);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done, isFalse);
  });
}
