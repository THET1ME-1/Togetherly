import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/models/chat_msg.dart';
import 'package:love_app/models/chat_sticker.dart';

void main() {
  group('стикер во вложении', () {
    test('поля стикера туда и обратно', () {
      const a = ChatAttachment(kind: ChatAttachKind.sticker, sid: 'love', fx: 'love');
      final j = a.toJson();
      expect(j, {'kind': 'sticker', 'sid': 'love', 'fx': 'love'});
      final b = ChatAttachment.fromJson(j)!;
      expect(b.kind, ChatAttachKind.sticker);
      expect(b.sid, 'love');
      expect(b.fx, 'love');
    });

    test('стикер не плитка альбома', () {
      const a = ChatAttachment(kind: ChatAttachKind.sticker, sid: 'ok');
      expect(a.isVisual, isFalse);
    });
  });

  group('платный эффект', () {
    test('бесплатные — как на сервере', () {
      expect(kFreeStickerFx, {'laugh', 'hello', 'ok', 'spoki'});
      expect(stickerFxNeedsPlus('love'), isTrue);
      expect(stickerFxNeedsPlus('laugh'), isFalse);
      expect(stickerFxNeedsPlus(''), isFalse);
    });
  });

  group('список стикеров', () {
    test('разбор index.json', () {
      final list = parseStickerIndex(
          '{"stickers":[{"id":"hello","name":{"ru":"Привет!","en":"Hello!"},"v":2,"new":true},'
          '{"id":"Плохо"},{"id":"love","name":{"ru":"Люблю тебя"}}]}');
      expect(list.map((s) => s.id), ['hello', 'love']);
      expect(list.first.isNew, isTrue);
      expect(list.first.stillUrl, '${kStickerBase}hello/still.png?v=2');
      expect(list.first.nameFor('de'), 'Hello!');
      expect(list[1].nameFor('en'), 'Люблю тебя');
    });

    test('мусор — пусто', () {
      expect(parseStickerIndex('не json'), isEmpty);
      expect(parseStickerIndex('{"stickers": 5}'), isEmpty);
    });
  });

  test('отправленные раньше стикеры: только свои', () {
    ChatMsg m(String uid, String sid) => ChatMsg(
      id: '$uid-$sid', uid: uid, name: '', text: '', ts: 1,
      attachments: [ChatAttachment(kind: ChatAttachKind.sticker, sid: sid)],
    );
    final feed = [m('me', 'hello'), m('partner', 'money'), const ChatMsg(id: 't', uid: 'me', name: '', text: 'привет', ts: 2)];
    expect(sentStickerIds(feed, 'me'), {'hello'});
    expect(sentStickerIds(feed, ''), isEmpty);
  });
}
