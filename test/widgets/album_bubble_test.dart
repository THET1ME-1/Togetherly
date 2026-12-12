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
    expect(find.byKey(const ValueKey('album-cancel')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('album-cancel')));
    expect(cancelled, isTrue);
  });
}
