import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/services/chat/chat_attach_flow.dart';
import 'package:love_app/services/chat/media_prep.dart';
import 'package:love_app/services/chat/picked_media.dart';

/// Путь от выбранного к отправке (скрепка, 12.12.2026).
void main() {
  const photo = PickedMedia(path: '/p/1.jpg', kind: ChatPickedKind.photo, w: 4032, h: 3024, bytes: 3000000, name: '1.jpg');
  const video = PickedMedia(
      path: '/p/2.mp4', kind: ChatPickedKind.video, w: 1080, h: 1920, ms: 18000, bytes: 40000000,
      name: '2.mp4', mime: 'video/mp4', thumb: '/p/2.jpg');

  test('выбранное переходит в заготовку с размерами, длительностью и кадром', () {
    final p = pendingFromPicked(photo);
    expect(p.kind, ChatAttachKind.photo);
    expect((p.path, p.w, p.h, p.size), ('/p/1.jpg', 4032, 3024, 3000000));
    final v = pendingFromPicked(video);
    expect(v.kind, ChatAttachKind.video);
    expect((v.ms, v.thumb, v.mime), (18000, '/p/2.jpg', 'video/mp4'));
  });

  group('пачки отправки', () {
    test('альбомом — одно сообщение с подписью', () {
      final b = attachBatches([photo, video, photo], caption: 'Море', album: true);
      expect(b.length, 1);
      expect(b.single.items.length, 3);
      expect(b.single.caption, 'Море');
    });

    test('без альбома — каждое отдельно, подпись у последнего', () {
      final b = attachBatches([photo, video, photo], caption: 'Море', album: false);
      expect(b.map((x) => x.items.length), [1, 1, 1]);
      expect(b.map((x) => x.caption), ['', '', 'Море']);
    });

    test('одно — одно сообщение в любом случае', () {
      expect(attachBatches([photo], caption: 'А', album: false).single.caption, 'А');
    });

    test('больше десяти не уходит одним сообщением', () {
      final b = attachBatches(List.filled(13, photo), caption: 'x', album: true);
      expect(b.map((x) => x.items.length), [10, 3]);
      expect(b.map((x) => x.caption), ['', 'x']);
    });
  });

  test('видео длиннее предела отсеивается, остальное остаётся', () {
    const long = PickedMedia(path: '/p/3.mp4', kind: ChatPickedKind.video, ms: 11 * 60 * 1000);
    final r = dropTooLong([photo, long, video], videoMinutes: 10);
    expect(r.kept, [photo, video]);
    expect(r.dropped, 1);
  });

  group('файлы', () {
    test('звук становится аудио, остальное — файлом', () {
      expect(chatFileKindOf('песня.MP3', null), ChatAttachKind.audio);
      expect(chatFileKindOf('x', 'audio/ogg'), ChatAttachKind.audio);
      expect(chatFileKindOf('запись.m4a', null), ChatAttachKind.audio);
      expect(chatFileKindOf('Билеты.pdf', 'application/pdf'), ChatAttachKind.file);
      // Фото «Файлом» — оригинал без сжатия, не альбом.
      expect(chatFileKindOf('IMG_1.HEIC', 'image/heic'), ChatAttachKind.file);
    });

    test('больше предела — отсеивается, пустые тоже', () {
      final r = dropTooBig([(path: '/a', name: 'a.pdf', size: 10), (path: '/b', name: 'b.zip', size: 300), (path: '/c', name: 'c', size: 0)],
          maxBytes: 200);
      expect(r.kept.map((f) => f.name), ['a.pdf']);
      expect(r.tooBig, 1);
    });

    test('аудио — с названием и исполнителем из файла, без них — имя файла', () {
      final a = pendingFromFile((path: '/a.mp3', name: 'a.mp3', size: 5), ms: 125000, title: 'Звёзды', artist: 'Группа');
      expect((a.kind, a.ms, a.att?.title, a.att?.artist), (ChatAttachKind.audio, 125000, 'Звёзды', 'Группа'));
      final f = pendingFromFile((path: '/b.pdf', name: 'b.pdf', size: 7));
      expect((f.kind, f.name, f.size, f.att), (ChatAttachKind.file, 'b.pdf', 7, null));
    });
  });

  group('качество', () {
    test('выбор человека запоминается и важнее сети', () {
      expect(resolveChatQuality(saved: 'economy', onMobile: false), ChatQuality.economy);
      expect(resolveChatQuality(saved: 'sharp', onMobile: true), ChatQuality.sharp);
    });
    test('без выбора — по сети: мобильная экономит', () {
      expect(resolveChatQuality(saved: null, onMobile: true), ChatQuality.economy);
      expect(resolveChatQuality(saved: null, onMobile: false), ChatQuality.sharp);
      expect(resolveChatQuality(saved: 'мусор', onMobile: false), ChatQuality.sharp);
    });
  });
}
