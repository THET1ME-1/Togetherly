import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/models/chat_msg.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:pocketbase/pocketbase.dart';

/// Вложения сообщения чата (скрепка, 12.12.2026). Колонка `attachments`
/// хранит объект `{items: [...], auto: bool}`; `auto` — текст сообщения
/// поставлен заглушкой для старых сборок, новые его не показывают.
void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  const photo = ChatAttachment(
    kind: ChatAttachKind.photo,
    url: 'pb://media/abc123def456ghi/p.webp',
    thumb: 'pb://media/abc123def456ghj/t.webp',
    blur: 'AAAA',
    w: 2560,
    h: 1920,
    size: 512000,
  );

  test('круговой разбор всех видов', () {
    final all = [
      photo,
      const ChatAttachment(kind: ChatAttachKind.video, url: 'pb://media/x/v.mp4', w: 1080, h: 1920, ms: 18000, size: 9000000, thumb: 'pb://media/x/t.webp'),
      const ChatAttachment(kind: ChatAttachKind.file, url: 'pb://media/x/a.pdf', name: 'Билеты.pdf', mime: 'application/pdf', size: 240000),
      const ChatAttachment(kind: ChatAttachKind.audio, url: 'pb://media/x/a.m4a', name: 'песня.m4a', ms: 201000, title: 'Пока мы горим', artist: 'Сансара'),
      const ChatAttachment(kind: ChatAttachKind.song, title: 'Пока мы горим', artist: 'Сансара', cover: 'https://i/c.jpg', preview: 'https://p/x.m4a', link: 'https://music.apple.com/x', ms: 30000),
      const ChatAttachment(kind: ChatAttachKind.place, lat: 47.02, lng: 28.83, title: 'Кофейня у парка', addr: 'ул. Пушкина, 12'),
      const ChatAttachment(kind: ChatAttachKind.live, lat: 47.02, lng: 28.83, until: 1765555555000),
    ];
    final raw = encodeAttachments(all, auto: true);
    final back = parseAttachments(raw);
    expect(back.auto, isTrue);
    expect(back.items.map((a) => a.toJson()).toList(),
        all.map((a) => a.toJson()).toList());
  });

  test('строка JSON и готовая карта читаются одинаково', () {
    final map = encodeAttachments([photo]);
    expect(parseAttachments(jsonEncode(map)).items.single.url, photo.url);
    expect(parseAttachments(map).items.single.url, photo.url);
  });

  test('старый вид — голый список — тоже читается', () {
    expect(parseAttachments([photo.toJson()]).items.single.w, 2560);
  });

  test('пусто, мусор и неизвестный вид — без падения', () {
    expect(parseAttachments(null).items, isEmpty);
    expect(parseAttachments('').items, isEmpty);
    expect(parseAttachments('не json').items, isEmpty);
    expect(parseAttachments({'items': [{'kind': 'hologram'}, 5, photo.toJson()]}).items.length, 1);
  });

  test('визуальных не больше десяти', () {
    final many = List.filled(14, photo);
    expect(parseAttachments(encodeAttachments(many)).items.length, 10);
  });

  test('пропорции: нули дают квадрат, остальное — ширина к высоте', () {
    expect(photo.aspect, closeTo(4 / 3, 1e-9));
    expect(const ChatAttachment(kind: ChatAttachKind.photo).aspect, 1);
    expect(photo.isVisual, isTrue);
    expect(const ChatAttachment(kind: ChatAttachKind.file).isVisual, isFalse);
  });

  test('сообщение из записи: вложения, заглушка не стала подписью', () {
    final rec = RecordModel.fromJson({
      'id': 'm1',
      'user_uid': 'u',
      'text': 'Фото',
      'ts': 1,
      'attachments': encodeAttachments([photo], auto: true),
    });
    final msg = ChatMsg.fromPb(rec);
    expect(msg.hasAttachments, isTrue);
    expect(msg.caption, '');
    expect(msg.text, 'Фото');

    final withCaption = ChatMsg.fromPb(RecordModel.fromJson({
      'id': 'm2',
      'text': 'Вот что купили',
      'ts': 1,
      'attachments': jsonEncode(encodeAttachments([photo])),
    }));
    expect(withCaption.caption, 'Вот что купили');
  });

  test('«Спрятать» держится только при фото или видео', () {
    expect(parseAttachments(encodeAttachments([photo], spoiler: true)).spoiler, isTrue);
    expect(
        parseAttachments(encodeAttachments(
                [const ChatAttachment(kind: ChatAttachKind.file, name: 'a')],
                spoiler: true))
            .spoiler,
        isFalse);
    final msg = ChatMsg.fromPb(RecordModel.fromJson({
      'id': 'm4',
      'ts': 1,
      'attachments': encodeAttachments([photo], spoiler: true),
    }));
    expect(msg.attachSpoiler, isTrue);
  });

  test('у удалённого сообщения вложений нет', () {
    final msg = ChatMsg.fromPb(RecordModel.fromJson({
      'id': 'm3',
      'deleted': true,
      'ts': 1,
      'attachments': encodeAttachments([photo]),
    }));
    expect(msg.hasAttachments, isFalse);
  });

  group('заглушка текста для старых сборок', () {
    test('одно фото', () => expect(attachmentsFallbackText([photo]), 'Фото'));
    test('альбом', () => expect(attachmentsFallbackText([photo, photo, photo]), 'Альбом · 3'));
    test('видео', () => expect(attachmentsFallbackText([const ChatAttachment(kind: ChatAttachKind.video)]), 'Видео'));
    test('файл', () => expect(attachmentsFallbackText([const ChatAttachment(kind: ChatAttachKind.file, name: 'Билеты.pdf')]), 'Файл: Билеты.pdf'));
    test('песня', () => expect(attachmentsFallbackText([const ChatAttachment(kind: ChatAttachKind.song, title: 'Пока мы горим', artist: 'Сансара')]), 'Песня: Пока мы горим — Сансара'));
    test('место', () => expect(attachmentsFallbackText([const ChatAttachment(kind: ChatAttachKind.place, title: 'Кофейня у парка')]), 'Место: Кофейня у парка'));
    test('живое место', () => expect(attachmentsFallbackText([const ChatAttachment(kind: ChatAttachKind.live)]), 'Делюсь, где я'));
  });

  group('правка подписи и остановка живого места', () {
    ChatMsg msg(List<ChatAttachment> items, {String text = 'Фото', bool auto = true}) => ChatMsg.fromPb(RecordModel.fromJson({
          'id': 'e1',
          'ts': 1,
          'text': text,
          'attachments': encodeAttachments(items, auto: auto),
        }));

    test('подпись появилась — текст она, заглушка снята', () {
      final f = captionEditFields(msg([photo]), '  Море ', 5);
      expect(f['text'], 'Море');
      final back = parseAttachments(f['attachments']);
      expect((back.auto, back.items.length), (false, 1));
    });

    test('подпись стёрли — снова заглушка и auto', () {
      final f = captionEditFields(msg([photo], text: 'Море', auto: false), '', 5);
      expect(f['text'], 'Фото');
      expect(parseAttachments(f['attachments']).auto, isTrue);
    });

    test('«Остановить» кончает срок сейчас, прошедший не трогает', () {
      const live = ChatAttachment(kind: ChatAttachKind.live, lat: 1, lng: 2, until: 10000);
      expect(parseAttachments(liveEndFields(msg([live]), 4000)['attachments']).items.single.until, 4000);
      expect(parseAttachments(liveEndFields(msg([live]), 20000)['attachments']).items.single.until, 10000);
    });
  });

  group('своё уведомление о сообщении со вложением', () {
    ChatMsg msg(List<ChatAttachment> items, {String text = '', bool auto = true}) => ChatMsg.fromPb(RecordModel.fromJson({
          'id': 'p1',
          'ts': 1,
          'text': text,
          'attachments': encodeAttachments(items, auto: auto),
        }));

    test('без подписи — заглушка на языке телефона, а не автора', () {
      // Автор писал по-английски: «Photo» в тексте; у нас — «Фото».
      expect(chatNotifBody(msg([photo], text: 'Photo')), 'Фото');
    });
    test('с подписью — подпись', () {
      expect(chatNotifBody(msg([photo], text: 'Вот море', auto: false)), 'Вот море');
    });
    test('обложка — миниатюра первого снимка, у файла — нет', () {
      const thumbed = ChatAttachment(
          kind: ChatAttachKind.video, url: 'pb://media/abc123def456ghi/v.mp4', thumb: 'pb://media/abc123def456ghx/t.webp');
      expect(attachmentsCoverPhoto([thumbed, photo]), 'pb://media/abc123def456ghx/t.webp');
      expect(attachmentsCoverPhoto([const ChatAttachment(kind: ChatAttachKind.file, url: 'pb://media/abc123def456ghi/a.pdf')]), '');
    });
  });
}
