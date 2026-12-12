import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/screens/chat/media_viewer_screen.dart';
import 'package:love_app/services/locale_service.dart';

/// Просмотр фото и видео из чата — экран 8 макета.
void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  final items = [
    for (var i = 0; i < 3; i++)
      ChatAttachment(kind: ChatAttachKind.photo, url: '/tmp/nope$i.jpg', w: 4032, h: 3024),
  ];

  Future<void> open(WidgetTester t,
      {bool mine = false,
      VoidCallback? onReply,
      Future<void> Function()? onDelete,
      VoidCallback? onShowInChat,
      double width = 390,
      double scale = 1}) async {
    t.view.physicalSize = Size(width * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
        child: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => openChatMediaViewer(
                ctx,
                messageId: 'm1',
                items: items,
                index: 1,
                author: 'Аня',
                at: DateTime(2026, 12, 12, 20, 41),
                caption: 'Вот что нашли на рынке',
                mine: mine,
                onReply: onReply,
                onDelete: onDelete,
                onShowInChat: onShowInChat,
              ),
              child: const Text('открыть'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('открыть'));
    await t.pumpAndSettle();
  }

  testWidgets('автор, «2 из 3», подпись и четыре действия', (t) async {
    await open(t);
    expect(find.text('Аня'), findsOneWidget);
    expect(find.textContaining('2 из 3'), findsOneWidget);
    expect(find.text('Вот что нашли на рынке'), findsOneWidget);
    // Действия — значками, как низ воспоминания; подписи во всплывающих подсказках.
    for (final a in ['Ответить', 'Сохранить', 'В воспоминания', 'Поделиться']) {
      expect(find.byTooltip(a), findsOneWidget);
    }
  });

  testWidgets('листание меняет счёт, полоска альбома переключает', (t) async {
    await open(t);
    await t.drag(find.byKey(const ValueKey('viewer-pager')), const Offset(-300, 0));
    await t.pumpAndSettle();
    expect(find.textContaining('3 из 3'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('viewer-thumb-0')));
    await t.pumpAndSettle();
    expect(find.textContaining('1 из 3'), findsOneWidget);
  });

  testWidgets('«Ответить» закрывает и отвечает', (t) async {
    var replied = 0;
    await open(t, onReply: () => replied++);
    await t.tap(find.byTooltip('Ответить'));
    await t.pumpAndSettle();
    expect(replied, 1);
    expect(find.text('Аня'), findsNothing);
  });

  testWidgets('удалить можно только своё', (t) async {
    await open(t);
    expect(find.byKey(const ValueKey('viewer-more')), findsNothing);
    await t.tap(find.byIcon(Icons.arrow_back_rounded));
    await t.pumpAndSettle();
    var deleted = 0;
    await open(t, mine: true, onDelete: () async => deleted++);
    await t.tap(find.byKey(const ValueKey('viewer-more')));
    await t.pumpAndSettle();
    expect(find.text('Удалить'), findsWidgets);
  });

  testWidgets('подсказка жестов и «Показать в чате» у любого снимка', (t) async {
    var shown = 0;
    await open(t, onShowInChat: () => shown++);
    expect(find.text('Щипок — приблизить, смахнуть вниз — закрыть'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('viewer-more')));
    await t.pumpAndSettle();
    expect(find.text('Показать в чате'), findsOneWidget);
    expect(find.text('Удалить'), findsNothing);
    await t.tap(find.text('Показать в чате'));
    await t.pumpAndSettle();
    expect(shown, 1);
  });

  testWidgets('смахивание вниз закрывает', (t) async {
    await open(t);
    await t.fling(find.byKey(const ValueKey('viewer-pager')), const Offset(0, 400), 1500);
    await t.pumpAndSettle();
    expect(find.text('Аня'), findsNothing);
  });

  testWidgets('щипок не сдвигает снимок и не закрывает', (t) async {
    await open(t);
    final c = t.getCenter(find.byKey(const ValueKey('viewer-pager')));
    final a = await t.startGesture(c, pointer: 1);
    final b = await t.startGesture(c + const Offset(0, 40), pointer: 2);
    for (var i = 0; i < 10; i++) {
      await a.moveBy(const Offset(0, -20));
      await b.moveBy(const Offset(0, 20));
      await t.pump(const Duration(milliseconds: 16));
    }
    final shift = t.widget<Transform>(find.ancestor(
      of: find.byKey(const ValueKey('viewer-pager')),
      matching: find.byType(Transform),
    ).first);
    expect(shift.transform.getTranslation().y, 0);
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    expect(find.text('Аня'), findsOneWidget);
  });

  testWidgets('320 точек, шрифт 1,3', (t) async {
    await open(t, width: 320, scale: 1.3);
    expect(t.takeException(), isNull);
  });
}
