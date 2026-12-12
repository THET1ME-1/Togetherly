import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/models/chat_msg.dart';
import 'package:love_app/screens/chat/chat_media_screen.dart';
import 'package:love_app/services/chat/chat_media_repo.dart';
import 'package:love_app/services/locale_service.dart';

/// «Медиа чата» — экран 9 макета.
void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  final dec = DateTime(DateTime.now().year, 12, 3).millisecondsSinceEpoch;
  ChatMsg photo(String id, String uid, int ts) => ChatMsg(
        id: id,
        uid: uid,
        name: 'Аня',
        text: '',
        ts: ts,
        attachments: const [ChatAttachment(kind: ChatAttachKind.photo, url: '/tmp/no.jpg', w: 10, h: 10)],
      );
  final photos = [photo('a', 'me', dec), photo('b', 'her', dec - 1000), photo('c', 'me', dec - 2000)];
  final files = [
    ChatMsg(id: 'f', uid: 'me', name: 'Я', text: '', ts: dec, attachments: const [
      ChatAttachment(kind: ChatAttachKind.file, url: 'pb://media/abc123def456ghi/b.pdf', name: 'Билеты.pdf', size: 2516582),
    ]),
  ];
  final stats = ChatMediaStats.fromJson({
    'tabs': {
      'visual': {'n': 3, 'bytes': 3000000},
      'file': {'n': 1, 'bytes': 2516582},
      'music': {'n': 0, 'bytes': 0},
      'voice': {'n': 431, 'bytes': 0},
      'places': {'n': 0, 'bytes': 0},
    },
    'bytes': 5516582,
    'months': {
      'visual': [
        {'month': monthKeyOf(dec), 'n': 3, 'bytes': 3000000},
      ],
    },
  });

  Future<List<ChatMsg>> pumpScreen(WidgetTester t, {double width = 390, double scale = 1}) async {
    final deleted = <ChatMsg>[];
    t.view.physicalSize = Size(width * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
        child: ChatMediaScreen(
          myUid: 'me',
          loadStats: () async => stats,
          loadPage: (tab, before) async =>
              (items: tab == ChatMediaTab.visual ? photos : (tab == ChatMediaTab.file ? files : <ChatMsg>[]), more: false),
          phoneBytes: () async => 340 * 1024 * 1024,
          onDelete: (list) async {
            deleted.addAll(list);
            return true;
          },
        ),
      ),
    ));
    await t.pumpAndSettle();
    return deleted;
  }

  testWidgets('вкладки с числами, месяц с числом и объёмом, сетка', (t) async {
    await pumpScreen(t);
    expect(find.text('Фото и видео 3'), findsOneWidget);
    expect(find.text('Голосовые 431'), findsOneWidget);
    expect(find.text('Декабрь'), findsOneWidget);
    expect(find.textContaining('3 · 2,9 МБ'), findsOneWidget);
    expect(find.byKey(const ValueKey('media-tile-a')), findsOneWidget);
    expect(find.textContaining('5,3 МБ хранится на сервере'), findsOneWidget);
    expect(find.textContaining('340 МБ'), findsOneWidget);
  });

  testWidgets('вкладка «Файлы» — список с именем и весом', (t) async {
    await pumpScreen(t);
    await t.tap(find.text('Файлы 1'));
    await t.pumpAndSettle();
    expect(find.text('Билеты.pdf'), findsOneWidget);
  });

  testWidgets('«Выбрать»: удалить можно только своё', (t) async {
    final deleted = await pumpScreen(t);
    await t.tap(find.text('Выбрать'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('media-tile-a')));
    await t.tap(find.byKey(const ValueKey('media-tile-b')));
    await t.pump();
    expect(find.text('Выбрано: 2'), findsOneWidget);
    final del = t.widget<TextButton>(find.widgetWithText(TextButton, 'Удалить'));
    expect(del.onPressed, isNull);
    await t.tap(find.byKey(const ValueKey('media-tile-b')));
    await t.tap(find.byKey(const ValueKey('media-tile-c')));
    await t.pump();
    await t.tap(find.widgetWithText(TextButton, 'Удалить'));
    await t.pumpAndSettle();
    expect(deleted.map((m) => m.id), ['a', 'c']);
  });

  testWidgets('320 точек, шрифт 1,3', (t) async {
    await pumpScreen(t, width: 320, scale: 1.3);
    expect(t.takeException(), isNull);
  });
}
