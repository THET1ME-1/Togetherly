import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Подпись входа (шаг 1, 17.12.2026).
///
/// Наши сборки подписывают каждый запрос, выдающий сессию: вход, регистрацию,
/// продление, входы через Google, Apple и ключ восстановления. Заголовки
/// `X-TG-Ts` (мс эпохи) и `X-TG-Sig` = HMAC-SHA256 (hex) от
/// «время\nМЕТОД\nпуть\nsha256(тело) hex» ключом [kAuthSignKey]. Ключ
/// приходит в сборку из секрета GitHub `TG_SIGN_KEY`, в репозитории его нет:
/// форк, собранный из кода, подписи не даст. Без ключа клиент ничего не
/// подписывает.
///
/// Пока сервер только считает (`pocketbase/pb_hooks/auth_sign.pb.js`), запрет
/// без подписи — шаг 2. Правило на сервере — `pb_hooks/auth_sign.js`, вектор
/// у обоих тестов общий.
const String kAuthSignKey = String.fromEnvironment('TG_SIGN_KEY');

class AuthSigner {
  AuthSigner(this._key);

  final String _key;

  /// Запросы, выдающие сессию: те же, что `authKind` на сервере.
  static const Set<String> _paths = {
    '/api/collections/users/auth-with-password',
    '/api/collections/users/auth-with-oauth2',
    '/api/collections/users/auth-refresh',
    '/api/collections/users/records',
    '/api/google/native',
    '/api/apple/native',
    '/api/restore-key/login',
  };

  static bool signs(String method, String path) => method == 'POST' && _paths.contains(path);

  Map<String, String> headersFor(String method, String path, List<int> body, {int? nowMs}) {
    final ts = '${nowMs ?? DateTime.now().millisecondsSinceEpoch}';
    final message = '$ts\n$method\n$path\n${sha256.convert(body)}';
    final sig = Hmac(sha256, utf8.encode(_key)).convert(utf8.encode(message));
    return {'X-TG-Ts': ts, 'X-TG-Sig': '$sig'};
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
    if (signer == null || !AuthSigner.signs(request.method, request.url.path)) return _inner.send(request);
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
    out.headers.addAll(signer.headersFor(out.method, out.url.path, out.bodyBytes));
    out.headers['X-TG-App'] = platform;
    out.headers['X-TG-Build'] = build;
    return _inner.send(out);
  }

  @override
  void close() => _inner.close();
}
