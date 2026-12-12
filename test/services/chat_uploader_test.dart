import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:love_app/services/chat/chat_uploader.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Загрузчик вложений чата (скрепка, 12.12.2026): маленькие файлы — одной
/// формой в `media`, большие — частями через hotpath с продолжением после
/// обрыва и даже после перезапуска приложения.
void main() {
  late Directory tmp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('upl');
  });
  tearDown(() => tmp.delete(recursive: true));

  Future<File> file(int bytes) async {
    final f = File('${tmp.path}/f_$bytes.bin');
    await f.writeAsBytes(List.generate(bytes, (i) => i % 251));
    return f;
  }

  ChatUploader uploader(http.Client client) => ChatUploader(
        client: client,
        baseUrl: 'https://t.example',
        token: () async => 'TOKEN',
        uid: () => 'me',
        smallLimit: 10,
      );

  test('маленький — одна форма в media, прогресс доходит до конца', () async {
    final f = await file(8);
    var requests = 0;
    final client = MockClient.streaming((req, body) async {
      requests++;
      expect(req.url.path, '/api/collections/media/records');
      expect(req.headers['Authorization'], 'TOKEN');
      final text = utf8.decode(await body.toBytes(), allowMalformed: true);
      expect(text, contains('name="group_id"'));
      expect(text, contains('chat_file'));
      return http.StreamedResponse(
          Stream.value(utf8.encode('{"id":"abc123def456ghi","file":"f_8_x.bin"}')), 200);
    });
    final sent = <int>[];
    final ref = await uploader(client).upload(f.path,
        groupId: 'pairA', kind: 'chat_file', onProgress: (s, t) => sent.add(s));
    expect(ref, 'pb://media/abc123def456ghi/f_8_x.bin');
    expect(requests, 1);
    expect(sent.last, sent.reduce((a, b) => a > b ? a : b));
    expect(sent.last, greaterThanOrEqualTo(8));
  });

  /// Поддельный hotpath: хранит дошедшее, рвёт связь на заданном куске.
  MockClient server({required List<int> received, int? dropOnPut, int chunk = 4}) {
    var puts = 0;
    return MockClient((req) async {
      final p = req.url.path;
      if (p == '/api/upload/start') {
        return http.Response(jsonEncode({'id': 'u1', 'chunk': chunk}), 200);
      }
      if (req.method == 'GET' && p == '/api/upload/u1') {
        return http.Response(jsonEncode({'received': received.length}), 200);
      }
      if (req.method == 'PUT' && p == '/api/upload/u1') {
        puts++;
        if (dropOnPut != null && puts == dropOnPut) {
          throw http.ClientException('обрыв');
        }
        final off = int.parse(req.url.queryParameters['offset']!);
        if (off != received.length) {
          return http.Response(jsonEncode({'received': received.length}), 409);
        }
        received.addAll(req.bodyBytes);
        return http.Response(jsonEncode({'received': received.length}), 200);
      }
      if (p == '/api/upload/u1/finish') {
        return http.Response(jsonEncode({'ref': 'pb://media/zzz123def456ghi/big.bin'}), 200);
      }
      return http.Response('{}', 404);
    });
  }

  test('большой — частями, собирается байт в байт', () async {
    final f = await file(23);
    final got = <int>[];
    final ref = await uploader(server(received: got)).upload(f.path, groupId: 'pairA', kind: 'chat_video');
    expect(ref, 'pb://media/zzz123def456ghi/big.bin');
    expect(got, await f.readAsBytes());
  });

  test('обрыв посередине — null, следующий раз продолжает с дошедшего', () async {
    final f = await file(23);
    final got = <int>[];
    final first = await uploader(server(received: got, dropOnPut: 3))
        .upload(f.path, groupId: 'pairA', kind: 'chat_video');
    expect(first, isNull, reason: 'очередь повторит позже');
    expect(got.length, 8);
    // «Перезапуск»: новый загрузчик, тот же файл — номер загрузки из prefs.
    final ref = await uploader(server(received: got)).upload(f.path, groupId: 'pairA', kind: 'chat_video');
    expect(ref, isNotNull);
    expect(got, await f.readAsBytes());
  });

  test('сервер говорит «у меня другое смещение» — подстраиваемся', () async {
    final f = await file(12);
    final got = <int>[...(await f.readAsBytes()).take(4)];
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(chatUploadPrefsKey(f.path, 12), 'u1');
    final ref = await uploader(server(received: got)).upload(f.path, groupId: 'pairA', kind: 'chat_file');
    expect(ref, isNotNull);
    expect(got, await f.readAsBytes());
  });

  test('отмена останавливает загрузку', () async {
    final f = await file(23);
    final got = <int>[];
    final cancel = ChatUploadCancel()..cancel();
    final ref = await uploader(server(received: got))
        .upload(f.path, groupId: 'pairA', kind: 'chat_video', cancel: cancel);
    expect(ref, isNull);
    expect(got, isEmpty);
  });

  test('больше предела — исключение, а не вечные повторы', () async {
    final f = await file(23);
    final client = MockClient((req) async => http.Response(jsonEncode({'ok': false, 'error': 'file too large'}), 413));
    expect(
      () => uploader(client).upload(f.path, groupId: 'pairA', kind: 'chat_video'),
      throwsA(isA<ChatUploadRefused>()),
    );
  });
}
