import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/models/chat_msg.dart';
import 'package:love_app/models/chat_sticker.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

    test('разовый эффект туда и обратно', () {
      const a = ChatAttachment(kind: ChatAttachKind.sticker, sid: 'love', fx: 'love', once: true);
      expect(a.toJson(), {'kind': 'sticker', 'sid': 'love', 'fx': 'love', 'once': 1});
      expect(ChatAttachment.fromJson(a.toJson())!.once, isTrue);
      expect(a.copyWith(until: 5).once, isTrue);
      expect(ChatAttachment.fromJson({'kind': 'sticker', 'sid': 'love', 'fx': 'love'})!.once, isFalse);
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

  group('первый эффект бесплатно', () {
    final c = StickerCatalog.instance;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      c.debugForgetTried();
    });

    test('у платного — до первой отправки, у бесплатных — всегда', () async {
      await c.loadTried('u1');
      expect(c.playsFree('love'), isTrue);
      await c.markTried('love');
      expect(c.playsFree('love'), isFalse);
      expect(c.playsFree('kiss'), isTrue);
      await c.markTried('hello');
      expect(c.playsFree('hello'), isTrue);
    });

    test('помнится после перезапуска и у каждого аккаунта своё', () async {
      await c.loadTried('u1');
      await c.markTried('love');
      c.debugForgetTried();
      await c.loadTried('u2');
      expect(c.playsFree('love'), isTrue);
      await c.loadTried('u1');
      expect(c.playsFree('love'), isFalse);
    });

    test('потраченное на другом телефоне приходит с сервера, своё не теряется', () async {
      await c.loadTried('u1');
      await c.markTried('love');
      await c.loadTried('u1', fetch: () async => {'file_mb': 200, 'fx_tried': ['kiss']});
      expect(c.playsFree('kiss'), isFalse);
      expect(c.playsFree('love'), isFalse);
    });

    test('сервер не ответил — остаётся прежнее', () async {
      await c.loadTried('u1');
      await c.markTried('love');
      await c.loadTried('u1', fetch: () async => throw Exception('нет сети'));
      expect(c.playsFree('love'), isFalse);
      await c.loadTried('u1', fetch: () async => {'file_mb': 200});
      expect(c.playsFree('love'), isFalse);
      expect(c.playsFree('kiss'), isTrue);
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

    test('место живого Ту на стикере', () {
      final list = parseStickerIndex('{"stickers":[{"id":"bday","v":3,"live":[-0.0175,-0.0965,1.0526,1.1579]},'
          '{"id":"love","live":[1,2]},{"id":"ok"}]}');
      expect(list.first.live, const Rect.fromLTWH(-0.0175, -0.0965, 1.0526, 1.1579));
      expect(list.first.liveUrl, '${kStickerBase}bday/live.webp?v=3');
      expect(list[1].live, isNull);
      expect(list[2].live, isNull);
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
