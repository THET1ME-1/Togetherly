import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/models/chat_audio_queue.dart';
import 'package:love_app/models/chat_msg.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/voice_player_service.dart';
import 'package:love_app/widgets/chat/attach/audio_bubble.dart';
import 'package:love_app/widgets/chat/attach/file_bubble.dart';
import 'package:love_app/widgets/chat/attach/mini_player_bar.dart';

/// Файл, аудио и песня в ленте и мини-плеер (экраны 4–5 макета, 12.12.2026).
void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  Future<void> pump(WidgetTester t, Widget child, {double width = 360, double scale = 1}) async {
    t.view.physicalSize = Size(width * 3, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: Center(child: SizedBox(width: width * 0.72, child: child))),
      ),
    ));
    await t.pump();
  }

  group('файл', () {
    const pdf = ChatAttachment(
        kind: ChatAttachKind.file, url: 'pb://media/abc123def456ghi/doc.pdf', name: 'Билеты на поезд.pdf',
        size: 2516582, mime: 'application/pdf');

    test('ярлык по расширению', () {
      expect(fileBadgeOf('a.PDF'), 'PDF');
      expect(fileBadgeOf('архив.tar.gz'), 'GZ');
      expect(fileBadgeOf('без точки'), '');
      expect(fileBadgeOf('очень.длинноерасширение'), 'ДЛИН');
    });

    testWidgets('имя, ярлык и вес; касание открывает', (t) async {
      var opened = 0;
      await pump(t, FileBubble(att: pdf, foreground: Colors.black, onOpen: () => opened++));
      expect(find.text('Билеты на поезд.pdf'), findsOneWidget);
      expect(find.text('PDF'), findsOneWidget);
      expect(find.textContaining('2,4 МБ'), findsOneWidget);
      await t.tap(find.byType(FileBubble));
      expect(opened, 1);
    });

    testWidgets('скачивание: кольцо с долей вместо ярлыка', (t) async {
      await pump(t, FileBubble(att: pdf, foreground: Colors.black, onOpen: () {}, progress: 0.3));
      expect(find.byKey(const ValueKey('file-progress')), findsOneWidget);
    });

    testWidgets('320 точек, шрифт 1,3 — длинное имя не вылезает', (t) async {
      const long = ChatAttachment(
          kind: ChatAttachKind.file, url: 'pb://media/abc123def456ghi/x.docx',
          name: 'Очень длинное название документа для поездки на море летом.docx', size: 120000);
      await pump(t, FileBubble(att: long, foreground: Colors.black, onOpen: () {}), width: 320, scale: 1.3);
      expect(t.takeException(), isNull);
    });
  });

  group('песня и аудио', () {
    const song = ChatAttachment(
        kind: ChatAttachKind.song, title: 'Звёзды', artist: 'Группа', preview: 'https://p.example/a.m4a',
        link: 'https://music.example/s/1', cover: '', ms: 30000);
    const audio = ChatAttachment(
        kind: ChatAttachKind.audio, url: 'pb://media/abc123def456ghi/a.mp3', name: 'запись.mp3', ms: 125000);

    testWidgets('название, исполнитель, «Слушать полностью» у песни', (t) async {
      var played = 0;
      Uri? opened;
      await pump(t, AudioBubble(
          att: song, messageId: 'm1', foreground: Colors.black, accent: Colors.pink,
          onPlay: () => played++, onOpenLink: (u) => opened = u));
      expect(find.text('Звёзды'), findsOneWidget);
      expect(find.text('Группа'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('audio-play')));
      expect(played, 1);
      await t.tap(find.text('Слушать полностью'));
      expect(opened.toString(), 'https://music.example/s/1');
    });

    testWidgets('аудиофайл без названия — имя файла и длительность', (t) async {
      await pump(t, AudioBubble(
          att: audio, messageId: 'm2', foreground: Colors.black, accent: Colors.pink, onPlay: () {}, onOpenLink: (_) {}));
      expect(find.text('запись.mp3'), findsOneWidget);
      expect(find.text('2:05'), findsOneWidget);
      expect(find.text('Слушать полностью'), findsNothing);
    });

    testWidgets('320 точек, шрифт 1,3', (t) async {
      await pump(t, AudioBubble(
          att: song, messageId: 'm1', foreground: Colors.black, accent: Colors.pink, onPlay: () {}, onOpenLink: (_) {}),
          width: 320, scale: 1.3);
      expect(t.takeException(), isNull);
    });
  });

  group('мини-плеер', () {
    testWidgets('виден, пока играет песня; голосовое его не показывает', (t) async {
      await pump(t, const MiniPlayerBar(playback: VoicePlayback(messageId: 'm1', title: 'Звёзды', artist: 'Группа', playing: true)));
      expect(find.text('Звёзды'), findsOneWidget);
      await pump(t, const MiniPlayerBar(playback: VoicePlayback(messageId: 'v1', playing: true)));
      expect(find.text('Звёзды'), findsNothing);
      expect(find.byKey(const ValueKey('mini-player')), findsNothing);
    });
  });

  group('очередь', () {
    ChatMsg msg(String id, int ts, List<ChatAttachment> a) =>
        ChatMsg(id: id, uid: 'u', name: 'А', text: '', ts: ts, attachments: a);
    const s = ChatAttachment(kind: ChatAttachKind.song, preview: 'x', title: 'a');
    const f = ChatAttachment(kind: ChatAttachKind.file, url: 'pb://media/abc123def456ghi/a.pdf');
    test('после песни — следующая песня или аудио ниже по ленте', () {
      final list = [msg('1', 1, [s]), msg('2', 2, [f]), msg('3', 3, [s]), msg('4', 4, [s])];
      expect(nextChatAudio(list, finishedId: '1')?.id, '3');
      expect(nextChatAudio(list, finishedId: '4'), isNull);
      expect(nextChatAudio(list, finishedId: 'нет'), isNull);
    });
  });
}
