import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/services/chat/chat_media_sender.dart';
import 'package:love_app/services/chat/media_prep.dart';
import 'package:love_app/services/locale_service.dart';

/// Отправка вложений очередью (скрепка, 12.12.2026): подготовка → загрузка
/// миниатюры → загрузка файла → сообщение. После обрыва и перезапуска уже
/// загруженное не грузится второй раз.
void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  late List<String> log;
  late Map<String, Map<String, dynamic>> cache;
  late Map<String, String> prepStore;
  late Map<String, dynamic>? sent;
  late Set<String> failUploads;
  late int maxBytes;

  ChatMediaSender sender() => ChatMediaSender(
        preparePhoto: (path, q) async {
          log.add('prep:$path:${q.name}');
          return PreparedMedia(
              kind: ChatPickedKind.photo, path: '$path.webp', thumbPath: '$path.t.webp',
              blur: 'B', w: 40, h: 30, size: 1000, mime: 'image/webp');
        },
        prepareVideo: (path, q, {required maxBytes, onProgress}) async {
          log.add('prep:$path');
          if (path.contains('huge')) throw const ChatMediaTooLarge(999, 10);
          return PreparedMedia(
              kind: ChatPickedKind.video, path: '$path.mp4', thumbPath: '$path.t.webp',
              blur: 'B', w: 1080, h: 1920, size: 5000, mime: 'video/mp4', ms: 18000);
        },
        upload: (path, {required groupId, required kind, mime, onProgress, cancel}) async {
          log.add('up:$kind:$path');
          if (failUploads.contains(path)) return null;
          return 'pb://media/${path.hashCode.abs().toString().padLeft(15, '0').substring(0, 15)}/f';
        },
        send: (groupId, id, msg) async {
          log.add('send');
          sent = msg;
          return true;
        },
        readCached: (id) async => cache[id]?['attachments'],
        patchCached: (id, fields) async => (cache[id] ??= {}).addAll(fields),
        deleteCached: (id) async {
          log.add('delete');
          cache.remove(id);
        },
        loadPrep: (key) async => prepStore[key],
        savePrep: (key, value) async => value == null ? prepStore.remove(key) : prepStore[key] = value,
        maxBytes: () async => maxBytes,
        fileExists: (path) async => true,
        deleteFile: (path) async {},
      );

  setUp(() {
    log = [];
    cache = {};
    prepStore = {};
    sent = null;
    failUploads = {};
    maxBytes = 1 << 30;
  });

  Map<String, dynamic> payload(List<Map<String, dynamic>> items, {String caption = ''}) => {
        'groupId': 'pairA',
        'id': 'm1',
        'quality': 'sharp',
        'caption': caption,
        'items': items,
        'msg': {'uid': 'me', 'name': 'Я', 'ts': 1},
      };

  test('фото: подготовка, миниатюра первой, потом файл, потом сообщение', () async {
    final ok = await sender().apply(payload([
      {'kind': 'photo', 'path': '/a'},
    ]));
    expect(ok, isTrue);
    expect(log, ['prep:/a:sharp', 'up:chat_thumb:/a.t.webp', 'up:chat_photo:/a.webp', 'send']);
    final atts = parseAttachments(sent!['attachments']);
    expect(atts.auto, isTrue, reason: 'подписи нет — в тексте заглушка');
    expect(sent!['text'], 'Фото');
    expect(atts.items.single.url, startsWith('pb://media/'));
    expect(atts.items.single.blur, 'B');
  });

  test('«Спрятать» доезжает до сообщения', () async {
    await sender().apply({
      ...payload([{'kind': 'photo', 'path': '/a'}]),
      'spoiler': true,
    });
    expect(parseAttachments(sent!['attachments']).spoiler, isTrue);
  });

  test('подпись остаётся текстом, заглушки нет', () async {
    await sender().apply(payload([{'kind': 'photo', 'path': '/a'}], caption: 'Вот'));
    expect(sent!['text'], 'Вот');
    expect(parseAttachments(sent!['attachments']).auto, isFalse);
  });

  test('обрыв на втором — первое не грузится повторно', () async {
    failUploads = {'/b.webp'};
    final first = await sender().apply(payload([
      {'kind': 'photo', 'path': '/a'},
      {'kind': 'photo', 'path': '/b'},
    ]));
    expect(first, isFalse);
    expect(sent, isNull);
    log.clear();
    failUploads = {};
    final second = await sender().apply(payload([
      {'kind': 'photo', 'path': '/a'},
      {'kind': 'photo', 'path': '/b'},
    ]));
    expect(second, isTrue);
    expect(log.where((l) => l.contains('/a')), isEmpty, reason: 'первое уже на сервере');
    expect(parseAttachments(sent!['attachments']).items.length, 2);
  });

  test('подготовленное после обрыва берётся готовым — видео не жмётся второй раз', () async {
    failUploads = {'/v.mp4'};
    await sender().apply(payload([{'kind': 'video', 'path': '/v'}]));
    log.clear();
    failUploads = {};
    await sender().apply(payload([{'kind': 'video', 'path': '/v'}]));
    expect(log.where((l) => l.startsWith('prep:')), isEmpty);
    expect(log, contains('up:chat_video:/v.mp4'));
  });

  test('слишком большое выпадает, остальное уходит', () async {
    final ok = await sender().apply(payload([
      {'kind': 'video', 'path': '/huge'},
      {'kind': 'photo', 'path': '/a'},
    ]));
    expect(ok, isTrue);
    expect(parseAttachments(sent!['attachments']).items.single.kind, ChatAttachKind.photo);
  });

  test('всё выпало — сообщение убирается, операция закрыта', () async {
    final ok = await sender().apply(payload([{'kind': 'video', 'path': '/huge'}]));
    expect(ok, isTrue);
    expect(sent, isNull);
    expect(log, contains('delete'));
  });

  test('файл больше предела выпадает без загрузки', () async {
    maxBytes = 10;
    final ok = await sender().apply(payload([
      {'kind': 'file', 'path': '/doc.pdf', 'name': 'doc.pdf', 'size': 500, 'mime': 'application/pdf'},
    ]));
    expect(ok, isTrue);
    expect(log.where((l) => l.startsWith('up:')), isEmpty);
  });

  test('песня и место — без файлов, как есть', () async {
    final song = const ChatAttachment(kind: ChatAttachKind.song, title: 'Т', artist: 'А', preview: 'https://p').toJson();
    final ok = await sender().apply(payload([{'kind': 'song', 'att': song}]));
    expect(ok, isTrue);
    expect(log, ['send']);
    expect(parseAttachments(sent!['attachments']).items.single.title, 'Т');
    expect(sent!['text'], 'Песня: Т — А');
  });

  test('файл уходит как есть, с именем', () async {
    await sender().apply(payload([
      {'kind': 'file', 'path': '/doc.pdf', 'name': 'Договор.pdf', 'size': 500, 'mime': 'application/pdf'},
    ]));
    final a = parseAttachments(sent!['attachments']).items.single;
    expect(a.kind, ChatAttachKind.file);
    expect(a.name, 'Договор.pdf');
    expect(a.size, 500);
    expect(log, contains('up:chat_file:/doc.pdf'));
  });
}
