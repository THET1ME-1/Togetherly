import 'dart:convert';
import 'dart:io' show HttpDate;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:love_app/services/network/auth_signer.dart';
import 'package:love_app/utils/auth_failure.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

/// Подпись входа (17.12.2026). Векторы — те же, что в
/// pocketbase/pb_hooks/auth_sign.test.js, посчитаны независимо в Python.
void main() {
  const ts = 1797465600000;
  const refresh = '/api/collections/users/auth-refresh';
  const password = '/api/collections/users/auth-with-password';

  test('вектор продления (с токеном) совпадает с сервером', () {
    final h = AuthSigner('test-key').headersFor('POST', refresh, utf8.encode('{}'), authorization: 'Bearer tok123', nowMs: ts);
    expect(h['X-TG-Sv'], '2');
    expect(h['X-TG-Ts'], '$ts');
    expect(h['X-TG-Sig'], '0c488a54ce2466cd9bc2860c630b7515cf3d3e8e6ad04bc2fc79fcb371e536c4');
  });

  test('кириллица в теле — подпись как на сервере', () {
    final body = utf8.encode('{"identity":"аня@почта.рф","password":"x"}');
    final h = AuthSigner('test-key').headersFor('POST', password, body, nowMs: ts);
    expect(h['X-TG-Sig'], '2dc35cd64f2ae3c2fe56ecfd5aa179b643fd118f21675d52ff4804d13dee65fb');
  });

  test('подписываются ровно входы, как authKind на сервере', () {
    for (final p in [
      password,
      '/api/collections/users/auth-with-oauth2',
      refresh,
      '/api/collections/users/records',
      '/api/google/native',
      '/api/apple/native',
      '/api/restore-key/login',
      '/api/auth/partner-reset/complete',
    ]) {
      expect(AuthSigner.signs('POST', p), isTrue, reason: p);
    }
    expect(AuthSigner.signs('GET', '/api/collections/users/records'), isFalse);
    expect(AuthSigner.signs('POST', '/api/collections/memories/records'), isFalse);
  });

  test('часы телефона поправляются по серверу', () {
    final s = AuthSigner('k');
    final now = DateTime.utc(2026, 12, 17, 12).millisecondsSinceEpoch;
    s.noteServerDate(HttpDate.format(DateTime.utc(2026, 12, 17, 15)), nowMs: now);
    expect(s.clockOffsetMs, 3 * 3600 * 1000);
    s.noteServerDate(HttpDate.format(DateTime.utc(2026, 12, 17, 12, 0, 20)), nowMs: now);
    expect(s.clockOffsetMs, 0, reason: 'меньше минуты — не трогаем');
    s.noteServerDate('мусор', nowMs: now);
    expect(s.clockOffsetMs, 0);
  });

  Future<http.BaseRequest> sent(http.BaseRequest req, AuthSigner? signer, {String? date}) async {
    http.BaseRequest? got;
    final c = SignedHttpClient(
      MockClient((r) async {
        got = r;
        return http.Response('{}', 200, headers: {'date': ?date});
      }),
      signer,
      build: '1.46.3+291 github',
      platform: 'android',
    );
    await c.send(req);
    return got!;
  }

  test('клиент подписывает вход вместе с токеном и не трогает остальное', () async {
    final signer = AuthSigner('test-key');
    final login = http.Request('POST', Uri.parse('https://togetherly.day$refresh'))
      ..headers['Authorization'] = 'Bearer tok123'
      ..body = '{}';
    final r = await sent(login, signer);
    final ts = int.parse(r.headers['X-TG-Ts']!);
    expect(r.headers['X-TG-Sig'], signer.headersFor('POST', refresh, utf8.encode('{}'), authorization: 'Bearer tok123', nowMs: ts)['X-TG-Sig']);
    expect(r.headers['X-TG-App'], 'android');
    expect(r.headers['X-TG-Build'], '1.46.3+291 github');
    expect((r as http.Request).body, '{}');

    final other = http.Request('POST', Uri.parse('https://togetherly.day/api/collections/memories/records'))..body = '{}';
    final o = await sent(other, signer);
    expect(o.headers.containsKey('X-TG-Sig'), isFalse);
    expect(o.headers.containsKey('X-TG-App'), isFalse);
  });

  test('ответ сервера двигает часы подписи', () async {
    final signer = AuthSigner('test-key');
    final later = DateTime.now().toUtc().add(const Duration(hours: 5));
    await sent(http.Request('GET', Uri.parse('https://togetherly.day/api/health')), signer, date: HttpDate.format(later));
    expect(signer.clockOffsetMs, closeTo(5 * 3600 * 1000, 5000));
  });

  test('отказ сервера без подписи (426) — «обновите», а не «неверный пароль»', () {
    expect(AuthFailure.of(ClientException(statusCode: 426, response: {'message': 'Обновите Togetherly, чтобы войти'})),
        AuthFailure.updateRequired);
  });

  test('без ключа (форк, своя сборка) ничего не добавляет', () async {
    final login = http.Request('POST', Uri.parse('https://togetherly.day$refresh'))..body = '{}';
    final r = await sent(login, null);
    expect(r.headers.containsKey('X-TG-Sig'), isFalse);
    expect(r.headers.containsKey('X-TG-App'), isFalse);
  });
}
