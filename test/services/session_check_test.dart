import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:love_app/models/upload_failure.dart';
import 'package:love_app/services/pb_media_service.dart';
import 'package:love_app/services/pocketbase_service.dart';
import 'package:love_app/services/session_check.dart';
import 'package:love_app/services/watch_history_service.dart';
import 'package:pocketbase/pocketbase.dart';

/// Вход умер на сервере, а срок в токене ещё не вышел (02.01.2027).
void main() {
  http.Response json(int code, Map<String, dynamic> body) =>
      http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});
  String token(String who) =>
      'h.${base64Url.encode(utf8.encode(jsonEncode({'id': who, 'exp': 4102444800})))}.s';

  /// Сервер из одной функции; [asked] — что у него спросили.
  PocketBase server(List<String> asked, http.Response Function(http.BaseRequest r) answer, {String who = 'a'}) =>
      PocketBase('http://localhost',
          httpClientFactory: () => MockClient.streaming((r, _) async {
                asked.add('${r.method} ${r.url.path.split('/collections/').last}');
                final a = answer(r);
                return http.StreamedResponse(Stream.value(a.bodyBytes), a.statusCode, headers: a.headers);
              }))
        ..authStore.save(token(who), RecordModel({'id': who}));

  final denied = json(400, {'status': 400, 'message': 'Failed to create record.', 'data': {}});
  final dead = json(401, {'status': 401, 'message': 'no', 'data': {}});

  test('отвергнутый вход не переспрашиваем десять минут, новый — сразу', () async {
    var now = DateTime(2027);
    final check = SessionCheck(now: () => now);
    final asked = <String>[];
    final pb = server(asked, (_) => dead);
    for (var i = 0; i < 20; i++) {
      expect(await check.ask(pb), SessionVerdict.dead);
    }
    expect(asked.length, 1);
    expect(check.dead.value, pb.authStore.token);
    now = now.add(const Duration(minutes: 11));
    await check.ask(pb);
    expect(asked.length, 2);
    pb.authStore.save(token('b'), null);
    await check.ask(pb);
    expect(asked.length, 3);
  });

  test('сбой сервера входом не считается', () async {
    final pb = server([], (_) => json(502, {}));
    expect(await SessionCheck().ask(pb), SessionVerdict.unknown);
  });

  test('фото с мёртвым входом — «войдите заново», а не «не удалось»', () async {
    final asked = <String>[];
    PocketBaseService().debugUse(
        server(asked, (r) => r.url.path.endsWith('auth-refresh') ? dead : denied, who: 'photo1'));
    final out = await PbMediaService().uploadBytesWithReason([1, 2], 'a.webp');
    expect(out.failure, UploadFailure.sessionExpired);
    expect(asked, ['POST media/records', 'POST users/auth-refresh']);
  });

  test('вход продлился — фото уходит со второго раза', () async {
    final asked = <String>[];
    PocketBaseService().debugUse(server(asked, (r) {
      if (r.url.path.endsWith('auth-refresh')) return json(200, {'token': token('photo2'), 'record': {'id': 'photo2'}});
      return asked.length == 1 ? denied : json(200, {'id': 'm1', 'file': 'a_1.webp'});
    }, who: 'photo2'));
    final out = await PbMediaService().uploadBytesWithReason([1, 2], 'a.webp');
    expect(out.ref, 'pb://media/m1/a_1.webp');
  });

  test('ошибка поля — не про вход', () {
    expect(
        looksLikeDeadSession(ClientException(statusCode: 400, response: {
          'message': 'Failed to create record.',
          'data': {'file': {'code': 'validation_file_size_limit'}},
        })),
        isFalse);
  });

  test('оба включили один ролик разом: место просмотра не теряется', () async {
    final asked = <String>[];
    PocketBaseService().debugUse(server(asked, (r) {
      if (r.method == 'GET') {
        // Первый поиск пуст, а ко второму строку уже завёл партнёр.
        final items = asked.length == 1 ? [] : [{'id': 'w1'}];
        return json(200, {'page': 1, 'perPage': 1, 'totalItems': items.length, 'totalPages': 1, 'items': items});
      }
      if (r.method == 'POST') {
        return json(400, {'message': 'Failed to create record.', 'data': {'url': {'code': 'validation_not_unique'}}});
      }
      return json(200, {'id': 'w1'});
    }));
    await WatchHistoryService.remember(groupId: 'g', url: 'https://youtu.be/x', title: 'Фильм');
    expect(asked.last, 'PATCH watch_history/records/w1');
  });
}
