import 'dart:convert';
import 'dart:io' show HttpDate;

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Подпись входа (17.12.2026).
///
/// Наши сборки подписывают каждый запрос, выдающий сессию: вход, регистрацию,
/// продление, входы через Google, Apple, ключ восстановления и сброс пароля
/// партнёром. Заголовки `X-TG-Sv` (версия формата), `X-TG-Ts` (мс эпохи по
/// часам сервера) и `X-TG-Sig` = HMAC-SHA256 (hex) ключом [kAuthSignKey] от
/// «2\nвремя\nМЕТОД\nпуть\nsha256(тело)\nsha256(Authorization)». Хеш
/// Authorization привязывает подпись продления к своему токену.
///
/// Ключ приходит в сборку из секрета GitHub `TG_SIGN_KEY`, в репозитории его
/// нет: форк, собранный из кода, подписи не даст. Без ключа клиент ничего не
/// подписывает. Правило на сервере — `pocketbase/pb_hooks/auth_sign.js`,
/// векторы у обоих тестов общие.
const String kAuthSignKey = String.fromEnvironment('TG_SIGN_KEY');

class AuthSigner {
  AuthSigner(this._key);

  final String _key;

  /// Сдвиг часов сервера против наших, мс: берётся из заголовка `Date`
  /// любого ответа сервера. Телефон со сбитыми часами иначе подписывал бы
  /// время, которое сервер не примет.
  int clockOffsetMs = 0;

  static const String version = '2';

  /// Запросы, выдающие сессию: те же, что `authKind` на сервере.
  static const Set<String> _paths = {
    '/api/collections/users/auth-with-password',
    '/api/collections/users/auth-with-oauth2',
    '/api/collections/users/auth-refresh',
    '/api/collections/users/records',
    '/api/google/native',
    '/api/apple/native',
    '/api/restore-key/login',
    '/api/auth/partner-reset/complete',
    '/api/auth/login-code',
  };

  static bool signs(String method, String path) => method == 'POST' && _paths.contains(path);

  Map<String, String> headersFor(String method, String path, List<int> body, {String authorization = '', int? nowMs}) {
    final ts = '${nowMs ?? DateTime.now().millisecondsSinceEpoch + clockOffsetMs}';
    final message = '$version\n$ts\n$method\n$path\n${sha256.convert(body)}\n${sha256.convert(utf8.encode(authorization))}';
    final sig = Hmac(sha256, utf8.encode(_key)).convert(utf8.encode(message));
    return {'X-TG-Sv': version, 'X-TG-Ts': ts, 'X-TG-Sig': '$sig'};
  }

  /// Запомнить часы сервера по заголовку `Date` ответа. Расхождение меньше
  /// минуты не трогаем: точность заголовка — секунда, а окно сервера — часы.
  void noteServerDate(String? date, {int? nowMs}) {
    if (date == null || date.isEmpty) return;
    try {
      final server = HttpDate.parse(date).millisecondsSinceEpoch;
      final diff = server - (nowMs ?? DateTime.now().millisecondsSinceEpoch);
      clockOffsetMs = diff.abs() < 60000 ? 0 : diff;
    } catch (_) {}
  }
}

/// Клиент PocketBase, подписывающий входы. Остальные запросы проходят как
/// есть, без лишнего чтения тела.
class SignedHttpClient extends http.BaseClient {
  SignedHttpClient(this._inner, this._signer, {required this.build, required this.platform});

  final http.Client _inner;
  final AuthSigner? _signer;

  /// «1.46.3+291 github» — по нему сервер видит, сколько людей уже на
  /// подписывающей сборке.
  final String build;

  /// `android` или `ios`.
  final String platform;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final signer = _signer;
    if (signer == null) return _inner.send(request);
    if (!AuthSigner.signs(request.method, request.url.path)) {
      final res = await _inner.send(request);
      signer.noteServerDate(res.headers['date']);
      return res;
    }
    // Тело нужно целиком: подпись берёт его хеш. У обычного запроса оно уже
    // в памяти, составной (регистрация с файлом) собирается и отправляется
    // готовыми байтами с теми же заголовками.
    final http.Request out;
    if (request is http.Request) {
      out = request;
    } else {
      final bytes = await request.finalize().toBytes();
      out = http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection
        ..bodyBytes = bytes;
    }
    final auth = out.headers.entries.where((e) => e.key.toLowerCase() == 'authorization').map((e) => e.value).firstOrNull ?? '';
    out.headers.addAll(signer.headersFor(out.method, out.url.path, out.bodyBytes, authorization: auth));
    out.headers['X-TG-App'] = platform;
    out.headers['X-TG-Build'] = build;
    final res = await _inner.send(out);
    signer.noteServerDate(res.headers['date']);
    return res;
  }

  @override
  void close() => _inner.close();
}
