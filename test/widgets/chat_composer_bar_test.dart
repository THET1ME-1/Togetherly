import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/chat/composer/chat_composer_bar.dart';

/// Поле ввода чата по варианту «А. Одна капсула» (выбор владельца 12.12.2026,
/// холст https://claude.ai/artifact/HnjR8qRiec9pXo9Hj5fo5K): всё внутри одной
/// капсулы высотой 52 — скрепка, текст, мордочка и кнопка записи кругами по
/// 44, отступ 4 со всех сторон. Владелец про прежнее: «кривой, иконки криво
/// по высоте и кнопки разные, фу».
void main() {
  Widget bar({
    String text = '',
    int lines = 1,
    List<Widget> banners = const [],
    Widget? replaceField,
    Widget? above,
  }) =>
      ChatComposerBar(
        attachButton: ComposerAttachButton(open: false, onTap: () {}),
        field: TextField(
          controller: TextEditingController(text: text),
          minLines: lines,
          maxLines: 5,
          decoration: composerFieldDecoration(hint: 'Сообщение'),
        ),
        fieldTrailing: const SizedBox(key: ValueKey('style'), width: 44, height: 44),
        sendButton: const SizedBox(width: 44, height: 44),
        banners: banners,
        filled: text.isNotEmpty,
        replaceField: replaceField,
        above: above,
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

  testWidgets('одна строка: капсула 52, кружки 44 по центру, отступ 4',
      (tester) async {
    await pump(tester, bar());
    final capsule = rectOf(tester, 'composer-capsule');
    final attach = rectOf(tester, 'composer-attach');
    final send = rectOf(tester, 'composer-send');
    expect(capsule.height, 52);
    expect(attach.size, const Size(44, 44));
    expect(send.size, const Size(44, 44));
    expect(attach.center.dy, closeTo(capsule.center.dy, 0.01));
    expect(send.center.dy, closeTo(capsule.center.dy, 0.01));
    expect(attach.left - capsule.left, closeTo(4, 0.01));
    expect(capsule.right - send.right, closeTo(4, 0.01));
  });

  testWidgets('мордочка и микрофон — один блок: щель 2', (tester) async {
    await pump(tester, bar());
    final style = rectOf(tester, 'style');
    final send = rectOf(tester, 'composer-send');
    expect(send.left - style.right, closeTo(kComposerSplitGap, 0.01));
    expect(kComposerSplitGap, 2);
  });

  testWidgets('несколько строк: капсула растёт, кружки держатся её низа',
      (tester) async {
    await pump(tester, bar(text: 'раз\nдва\nтри', lines: 3));
    final capsule = rectOf(tester, 'composer-capsule');
    final attach = rectOf(tester, 'composer-attach');
    final send = rectOf(tester, 'composer-send');
    expect(capsule.height, greaterThan(52));
    expect(capsule.bottom - attach.bottom, closeTo(4, 0.01));
    expect(capsule.bottom - send.bottom, closeTo(4, 0.01));
  });

  testWidgets('ответ лежит внутри капсулы, над строкой ввода', (tester) async {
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
    final capsule = rectOf(tester, 'composer-capsule');
    final attach = rectOf(tester, 'composer-attach');
    expect(banner.top, greaterThan(capsule.top));
    expect(banner.left, greaterThan(capsule.left));
    expect(banner.right, lessThan(capsule.right));
    expect(banner.bottom, lessThanOrEqualTo(attach.top));
  });

  testWidgets('запись: строка записи в капсуле, кнопка та же, подсказка над',
      (tester) async {
    await pump(
      tester,
      bar(
        replaceField: const SizedBox(key: ValueKey('rec'), height: 44),
        above: const Text('влево — отмена', key: ValueKey('hint')),
      ),
    );
    final capsule = rectOf(tester, 'composer-capsule');
    expect(capsule.height, 52);
    expect(find.byKey(const ValueKey('composer-attach')), findsNothing);
    expect(rectOf(tester, 'composer-send').size, const Size(44, 44));
    expect(tester.getRect(find.byKey(const ValueKey('hint'))).bottom,
        lessThanOrEqualTo(capsule.top));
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
