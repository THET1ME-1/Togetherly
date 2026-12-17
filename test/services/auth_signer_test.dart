import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:love_app/services/network/auth_signer.dart';

/// Подпись входа (шаг 1, 17.12.2026). Векторы — те же, что в
/// pocketbase/pb_hooks/auth_sign.test.js, посчитаны независимо в Python.
void main() {
  const ts = 1797465600000;
  const refresh = '/api/collections/users/auth-refresh';
  const password = '/api/collections/users/auth-with-password';

  test('вектор продления совпадает с сервером', () {
    final h = AuthSigner('test-key').headersFor('POST', refresh, utf8.encode('{}'), nowMs: ts);
    expect(h['X-TG-Ts'], '$ts');
    expect(h['X-TG-Sig'], '481d75bd0aef09d6ffa51c825c8e13ecf2ed8fcd85988f56013b69cace652055');
  });

  test('кириллица в теле — подпись как на сервере', () {
    final body = utf8.encode('{"identity":"аня@почта.рф","password":"x"}');
    final h = AuthSigner('test-key').headersFor('POST', password, body, nowMs: ts);
    expect(h['X-TG-Sig'], '4eebc71230af72e6c0f555e1964418cffef492a03c0786ae97416ce94fcd5cc4');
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
    ]) {
      expect(AuthSigner.signs('POST', p), isTrue, reason: p);
    }
    expect(AuthSigner.signs('GET', '/api/collections/users/records'), isFalse);
    expect(AuthSigner.signs('PATCH', '/api/collections/users/records/abc'), isFalse);
    expect(AuthSigner.signs('POST', '/api/collections/memories/records'), isFalse);
  });

  Future<http.BaseRequest> sent(http.BaseRequest req, AuthSigner? signer) async {
    http.BaseRequest? got;
    final c = SignedHttpClient(
      MockClient((r) async {
        got = r;
        return http.Response('{}', 200);
      }),
      signer,
      build: '1.46.3+291 github',
      platform: 'android',
    );
    await c.send(req);
    return got!;
  }

  test('клиент подписывает вход и не трогает остальное', () async {
    final login = http.Request('POST', Uri.parse('https://togetherly.day$password'))..body = '{"identity":"a@b.c"}';
    final r = await sent(login, AuthSigner('test-key'));
    expect(r.headers['X-TG-Sig'], hasLength(64));
    expect(r.headers['X-TG-App'], 'android');
    expect(r.headers['X-TG-Build'], '1.46.3+291 github');
    // Тело дошло как было.
    expect((r as http.Request).body, '{"identity":"a@b.c"}');

    final other = http.Request('POST', Uri.parse('https://togetherly.day/api/collections/memories/records'))..body = '{}';
    final o = await sent(other, AuthSigner('test-key'));
    expect(o.headers.containsKey('X-TG-Sig'), isFalse);
    expect(o.headers.containsKey('X-TG-App'), isFalse);
  });

  test('без ключа (форк, своя сборка) ничего не добавляет', () async {
    final login = http.Request('POST', Uri.parse('https://togetherly.day$refresh'))..body = '{}';
    final r = await sent(login, null);
    expect(r.headers.containsKey('X-TG-Sig'), isFalse);
    expect(r.headers.containsKey('X-TG-App'), isFalse);
  });
}
