import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/chat/composer/chat_composer_bar.dart';

/// Поле ввода чата по направлению «Б. Печенька» (макет 12.12.2026): скрепка,
/// поле и кнопка записи одной высоты 52 на одной линии. Владелец про прежнее:
/// «кривой, иконки криво по высоте и кнопки разные, фу».
void main() {
  Widget bar({
    String text = '',
    int lines = 1,
    List<Widget> banners = const [],
  }) =>
      ChatComposerBar(
        attachButton: ComposerAttachButton(open: false, onTap: () {}),
        field: TextField(
          controller: TextEditingController(text: text),
          minLines: lines,
          maxLines: 5,
          decoration: composerFieldDecoration(hint: 'Сообщение'),
        ),
        fieldTrailing: const SizedBox(width: 44, height: 44),
        sendButton: const SizedBox(width: 52, height: 52),
        banners: banners,
        filled: text.isNotEmpty,
      );

  Future<void> pump(WidgetTester tester, Widget child,
      {Size size = const Size(390, 300), double scale = 1}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = size * 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: child)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Rect rectOf(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey(key)));

  testWidgets('одна строка: три элемента по 52 и общий центр', (tester) async {
    await pump(tester, bar());
    final attach = rectOf(tester, 'composer-attach');
    final field = rectOf(tester, 'composer-field');
    final send = rectOf(tester, 'composer-send');
    expect(attach.height, 52);
    expect(field.height, 52);
    expect(send.height, 52);
    expect(attach.center.dy, closeTo(field.center.dy, 0.01));
    expect(send.center.dy, closeTo(field.center.dy, 0.01));
    // Промежутки одинаковые.
    expect(field.left - attach.right, closeTo(send.left - field.right, 0.01));
  });

  testWidgets('несколько строк: поле растёт, кнопки держатся его низа',
      (tester) async {
    await pump(tester, bar(text: 'раз\nдва\nтри', lines: 3));
    final attach = rectOf(tester, 'composer-attach');
    final field = rectOf(tester, 'composer-field');
    final send = rectOf(tester, 'composer-send');
    expect(field.height, greaterThan(52));
    expect(attach.bottom, closeTo(field.bottom, 0.01));
    expect(send.bottom, closeTo(field.bottom, 0.01));
  });

  testWidgets('ответ встаёт над полем и не шире его', (tester) async {
    await pump(
      tester,
      bar(banners: [
        ComposerBanner(
          key: const ValueKey('reply'),
          icon: Icons.reply_rounded,
          title: 'Ответ Ане',
          text: 'Покажи, что вы там купили',
          onClose: () {},
        ),
      ]),
    );
    final banner = tester.getRect(find.byKey(const ValueKey('reply')));
    final field = rectOf(tester, 'composer-field');
    expect(banner.bottom, lessThanOrEqualTo(field.top));
    expect(banner.left, greaterThanOrEqualTo(field.left - 0.01));
    expect(banner.right, lessThanOrEqualTo(field.right + 0.01));
  });

  testWidgets('скрепка поворачивается в крестик, пока лист открыт',
      (tester) async {
    await pump(tester, ComposerAttachButton(open: true, onTap: () {}));
    final rot = tester.widget<AnimatedRotation>(find.byType(AnimatedRotation));
    expect(rot.turns, 0.125);
  });

  testWidgets('320 точек и шрифт 1,3: без переполнений', (tester) async {
    await pump(
      tester,
      bar(
        text: 'Апельсины, сыр и тот хлеб с орехами, который ты любишь',
        lines: 1,
        banners: [
          ComposerBanner(
            icon: Icons.reply_rounded,
            title: 'Ответ Ане',
            text: 'Покажи, что вы там купили, очень хочу посмотреть',
            onClose: () {},
          ),
        ],
      ),
      size: const Size(320, 400),
      scale: 1.3,
    );
    expect(tester.takeException(), isNull);
  });
}
