import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/album_layout.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/services/chat/attach_send_status.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/chat/attach/album_grid.dart';

/// Альбом в пузыре (экран 3 макета, 12.12.2026).
void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  const blur =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
  // Картинки — пути с телефона: сетевой кэш в тестовых часах оставляет
  // таймеры, а здесь проверяется раскладка и касания, не загрузка.
  List<ChatAttachment> album(int n, {bool local = true}) => [
        for (var i = 0; i < n; i++)
          ChatAttachment(
            kind: i == 1 ? ChatAttachKind.video : ChatAttachKind.photo,
            url: local ? '/tmp/nope$i.jpg' : 'pb://media/abc123def456gh$i/p.webp',
            thumb: local ? '' : 'pb://media/abc123def456gx$i/t.webp',
            blur: blur,
            w: i.isEven ? 4032 : 1080,
            h: i.isEven ? 3024 : 1920,
            ms: i == 1 ? 18000 : 0,
          ),
      ];

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: child))));
    await tester.pump();
  }

  testWidgets('альбом встаёт размером раскладки ещё без картинок', (tester) async {
    final items = album(5);
    await pump(tester, AlbumGrid(messageId: 'm', items: items, width: 250, onOpen: (_) {}));
    final want = layoutAlbum([for (final a in items) a.aspect], 250).size;
    expect(tester.getSize(find.byType(AlbumGrid)), want);
  });

  testWidgets('у видео — длительность', (tester) async {
    await pump(tester, AlbumGrid(messageId: 'm', items: album(3), width: 250, onOpen: (_) {}));
    expect(find.text('0:18'), findsOneWidget);
  });

  testWidgets('касание плитки открывает её номер', (tester) async {
    int? opened;
    await pump(tester, AlbumGrid(messageId: 'm', items: album(3), width: 250, onOpen: (i) => opened = i));
    await tester.tap(find.byKey(const ValueKey('album-tile-2')));
    expect(opened, 2);
  });

  testWidgets('«Спрятать»: под пеленой, касание раскрывает, а не открывает', (tester) async {
    int? opened;
    await pump(tester,
        AlbumGrid(messageId: 'sp1', items: album(2), width: 250, spoiler: true, onOpen: (i) => opened = i));
    expect(find.byKey(const ValueKey('album-spoiler')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('album-tile-0')));
    await tester.pumpAndSettle();
    expect(opened, isNull);
    expect(find.byKey(const ValueKey('album-spoiler')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('album-tile-0')));
    expect(opened, 0);
  });

  group('строка отправки', () {
    const mb = 1024 * 1024;
    final items = [
      for (final s in [2 * mb, 2 * mb, (0.6 * mb).round()])
        ChatAttachment(kind: ChatAttachKind.photo, url: '/tmp/x.jpg', size: s),
    ];
    test('грузится: номер и байты', () {
      expect(albumSendingLine(const AttachSendState(AttachSendPhase.uploading, 0.4565, 0, 3), items, online: true),
          'Отправляется 1 из 3 · 2,1 из 4,6 МБ');
    });
    test('готовится', () {
      expect(albumSendingLine(const AttachSendState(AttachSendPhase.preparing, 0.33, 1, 3), items, online: true),
          'Готовится 2 из 3');
    });
    test('нет сети — уйдёт, как появится; иначе ждёт очереди', () {
      expect(albumSendingLine(null, items, online: false), 'Нет сети — отправится, как появится');
      expect(albumSendingLine(null, items, online: true), 'Ждёт отправки');
    });
  });

  testWidgets('одно видео: кнопка и «0:18 · 14 МБ»', (tester) async {
    await pump(
        tester,
        AlbumGrid(messageId: 'v', width: 210, onOpen: (_) {}, items: const [
          ChatAttachment(kind: ChatAttachKind.video, url: '/tmp/v.mp4', w: 1080, h: 1920, ms: 18000, size: 14 * 1024 * 1024),
        ]));
    expect(find.byKey(const ValueKey('album-play')), findsOneWidget);
    expect(find.text('0:18 · 14 МБ'), findsOneWidget);
  });

  testWidgets('своя отправка: кольцо загрузки и крестик отмены', (tester) async {
    var cancelled = false;
    AttachSendStatus.instance.set('send1', const AttachSendState(AttachSendPhase.uploading, 0.4, 0, 3));
    addTearDown(() => AttachSendStatus.instance.clear('send1'));
    await pump(
      tester,
      AlbumGrid(
          messageId: 'send1',
          items: album(3, local: true),
          width: 250,
          sending: true,
          onOpen: (_) {},
          onCancel: () => cancelled = true),
    );
    // Кольцо — на каждой ещё не ушедшей плитке.
    expect(find.byKey(const ValueKey('album-cancel-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('album-cancel-2')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('album-cancel-0')));
    expect(cancelled, isTrue);
  });
}
