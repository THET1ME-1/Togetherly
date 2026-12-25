import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as old;
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/offline/cache_cipher.dart';
import 'package:love_app/services/offline/cache_migration.dart';
import 'package:sembast/sembast_io.dart';

/// Шифрование офлайн-кэша: без него вся переписка пары лежала на диске открытым
/// json (`files/offline/pb_cache.db`) и уезжала в автобэкап Google.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('cache_cipher_test');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  // 29.11.2026 шифр переехал с `encrypt` (pointycastle, 3,9 мс на запись —
  // уплотнение базы при запуске держало главный поток больше секунды) на
  // `cryptography` (0,23 мс). Формат строки тот же: base64(IV ‖ шифр ‖ тег).
  // Строки, записанные выпущенными сборками, обязаны читаться, а новые —
  // читаться прежней сборкой, если человек откатится.
  group('совместимость с прежним шифром', () {
    final key = CacheCipher.generateKey();
    final legacy = old.Encrypter(old.AES(old.Key(key), mode: old.AESMode.gcm));
    const value = {'id': 'm1', 'text': 'люблю тебя', 'n': 3};

    test('строку прежней сборки новая читает', () {
      final iv = old.IV.fromSecureRandom(12);
      final body = legacy.encrypt(json.encode(value), iv: iv);
      final line = base64.encode(<int>[...iv.bytes, ...body.bytes]);
      expect(CacheCipher.codec(key).codec!.decode(line), value);
    });

    test('строку новой прежняя читает', () {
      final line = CacheCipher.codec(key).codec!.encode(value);
      final all = base64.decode(line);
      final iv = old.IV(Uint8List.sublistView(all, 0, 12));
      final text = legacy.decrypt(old.Encrypted(Uint8List.sublistView(all, 12)), iv: iv);
      expect(json.decode(text), value);
    });
  });

  group('CacheCipher', () {
    test('Ключ — 32 случайных байта, два вызова дают разные ключи', () {
      final a = CacheCipher.generateKey();
      final b = CacheCipher.generateKey();
      expect(a.length, 32);
      expect(b.length, 32);
      expect(a, isNot(equals(b)));
    });

    test('Раскодирует обратно ровно то, что закодировали', () {
      final codec = CacheCipher.codec(CacheCipher.generateKey()).codec!;
      final value = {
        'id': 'msg1',
        'text': 'люблю тебя',
        'ts': 1753500000000,
        'reactions': {'u1': '❤️'},
        'nested': [
          1,
          true,
          null,
          {'a': 'b'},
        ],
      };
      expect(codec.decode(codec.encode(value)), equals(value));
    });

    test('В шифртексте нет открытого текста', () {
      final codec = CacheCipher.codec(CacheCipher.generateKey()).codec!;
      final line = codec.encode({'text': 'секретная фраза'});
      expect(line.contains('секретная'), isFalse);
      expect(line.contains('text'), isFalse);
    });

    test('Одно значение шифруется каждый раз по-новому (случайный IV)', () {
      final codec = CacheCipher.codec(CacheCipher.generateKey()).codec!;
      const value = {'text': 'одно и то же'};
      expect(codec.encode(value), isNot(equals(codec.encode(value))));
    });

    test('Чужой ключ не расшифровывает', () {
      final mine = CacheCipher.codec(CacheCipher.generateKey()).codec!;
      final theirs = CacheCipher.codec(CacheCipher.generateKey()).codec!;
      final line = mine.encode({'text': 'не для чужих глаз'});
      expect(() => theirs.decode(line), throwsA(anything));
    });

    test('Подпись зависит от ключа: чужой ключ базу не откроет', () async {
      final key = CacheCipher.generateKey();
      final path = '${tmp.path}/enc.db';
      final store = stringMapStoreFactory.store('col_chat_messages');

      final db = await databaseFactoryIo.openDatabase(path,
          codec: CacheCipher.codec(key));
      await store.record('m1').put(db, {'text': 'привет'});
      await db.close();

      final reopened = await databaseFactoryIo.openDatabase(path,
          codec: CacheCipher.codec(key));
      expect((await store.record('m1').get(reopened))?['text'], 'привет');
      await reopened.close();

      await expectLater(
        databaseFactoryIo.openDatabase(path,
            codec: CacheCipher.codec(CacheCipher.generateKey())),
        throwsA(anything),
      );
    });

    test('На диске файла базы нет открытого текста сообщения', () async {
      final path = '${tmp.path}/ondisk.db';
      final db = await databaseFactoryIo.openDatabase(path,
          codec: CacheCipher.codec(CacheCipher.generateKey()));
      await stringMapStoreFactory
          .store('col_chat_messages')
          .record('m1')
          .put(db, {'text': 'совершенно секретно', 'user_name': 'Саша'});
      await db.close();

      final raw = await File(path).readAsString();
      expect(raw.contains('совершенно секретно'), isFalse);
      expect(raw.contains('Саша'), isFalse);
    });
  });

  group('Миграция открытого кэша в зашифрованный', () {
    test('Переносит записи всех сторов, включая очередь отправки', () async {
      final plain = '${tmp.path}/pb_cache.db';
      final enc = '${tmp.path}/pb_cache_enc.db';
      final messages = stringMapStoreFactory.store('col_chat_messages');
      final outbox = intMapStoreFactory.store('outbox');
      final meta = stringMapStoreFactory.store('sync_meta');

      final old = await databaseFactoryIo.openDatabase(plain);
      await messages.record('m1').put(old, {'id': 'm1', 'text': 'скучаю'});
      await outbox.record(1).put(old, {'op': 'chatUpsert', 'id': 'm2'});
      await meta.record('_owner').put(old, {'uid': 'u1'});
      await old.close();

      final key = CacheCipher.generateKey();
      final moved = await CacheMigration.plainToEncrypted(
        factory: databaseFactoryIo,
        plainPath: plain,
        encryptedPath: enc,
        codec: CacheCipher.codec(key),
      );

      expect(moved, isTrue);
      expect(await File(plain).exists(), isFalse,
          reason: 'открытый файл обязан исчезнуть, иначе утечка остаётся');

      final db =
          await databaseFactoryIo.openDatabase(enc, codec: CacheCipher.codec(key));
      expect((await messages.record('m1').get(db))?['text'], 'скучаю');
      expect((await outbox.record(1).get(db))?['op'], 'chatUpsert');
      expect((await meta.record('_owner').get(db))?['uid'], 'u1');
      await db.close();

      expect((await File(enc).readAsString()).contains('скучаю'), isFalse);
    });

    test('Нечего переносить — возвращает false и ничего не создаёт', () async {
      final moved = await CacheMigration.plainToEncrypted(
        factory: databaseFactoryIo,
        plainPath: '${tmp.path}/нет-такого.db',
        encryptedPath: '${tmp.path}/enc.db',
        codec: CacheCipher.codec(CacheCipher.generateKey()),
      );
      expect(moved, isFalse);
      expect(await File('${tmp.path}/enc.db').exists(), isFalse);
    });

    test('Битый открытый файл не роняет запуск и удаляется', () async {
      final plain = '${tmp.path}/broken.db';
      await File(plain).writeAsString('{это не sembast\nмусор');

      final moved = await CacheMigration.plainToEncrypted(
        factory: databaseFactoryIo,
        plainPath: plain,
        encryptedPath: '${tmp.path}/enc.db',
        codec: CacheCipher.codec(CacheCipher.generateKey()),
      );

      expect(moved, isFalse);
      expect(await File(plain).exists(), isFalse,
          reason: 'нечитаемый открытый кэш всё равно уносим с диска');
    });
  });

  test('readAhead расшифровывает в фоне ровно то, что прочитал бы sembast', () async {
    final key = CacheCipher.generateKey();
    final path = '${tmp.path}/ahead.db';
    final store = stringMapStoreFactory.store('col_chat');
    var db = await databaseFactoryIo.openDatabase(path, codec: CacheCipher.codec(key));
    await db.transaction((t) async {
      for (var i = 0; i < 600; i++) {
        await store.record('r$i').put(t, {'id': 'r$i', 'text': 'сообщение $i ' * 8, 'list': [i, {'k': i}]});
      }
    });
    await store.record('r5').delete(db);
    final want = {for (final r in await store.find(db)) r.key: r.value};
    await db.close();

    final ready = await CacheCipher.readAhead(path, key);
    expect(ready.length, greaterThan(590));
    db = await databaseFactoryIo.openDatabase(path, codec: CacheCipher.codec(key, ready: ready));
    expect(ready, isEmpty, reason: 'каждая строка пришла готовой');
    expect({for (final r in await store.find(db)) r.key: r.value}, want);
    // Готовая запись — обычная: правится и сохраняется.
    await store.record('r7').update(db, {'text': 'новое'});
    await db.close();
    db = await databaseFactoryIo.openDatabase(path, codec: CacheCipher.codec(key));
    expect((await store.record('r7').get(db))!['text'], 'новое');
    await db.close();

    // Чужой ключ и пропавший файл — пусто, дальше разбирается sembast.
    expect(await CacheCipher.readAhead(path, CacheCipher.generateKey()), isEmpty);
    expect(await CacheCipher.readAhead('$path.нет', key), isEmpty);
  });
}
