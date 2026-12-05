import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'pocketbase_service.dart';

/// Вход без пароля на новом Android-телефоне (Restore Credentials).
///
/// После входа приложение молча заводит ключ: закрытая часть живёт в сервисах
/// Google Play и переезжает на новый телефон вместе с резервной копией,
/// открытую хранит сервер (`pb_hooks/restore_key.pb.js`, `hotpath/restore_keys.py`).
/// На новом телефоне без сессии приложение подписывает этим ключом вызов
/// сервера и получает обычный токен. Требование Google Play с 01.04.2027.
///
/// Человек ничего не видит. Любая неудача — обычный экран входа, причина
/// уходит в Bugsink. Ответ сервера 404 (`/opt/hotpath/restore.off`) выключает
/// всё до следующего запуска.
class RestoreKeyService {
  RestoreKeyService({
    RestoreKeyNative? native,
    RestoreApi? api,
    bool Function()? isAndroid,
    String? Function()? uid,
    String? Function()? token,
    void Function(Map<String, dynamic> res)? saveSession,
    void Function(String what, String why)? report,
    this.restoreBudget = const Duration(seconds: 4),
  })  : _native = native ?? const RestoreKeyChannel(),
        _api = api ?? _pbApi,
        _isAndroid = isAndroid ?? (() => !kIsWeb && Platform.isAndroid),
        _uid = uid ?? (() => PocketBaseService().userId),
        _token = token ?? _pbToken,
        _saveSession = saveSession ?? _pbSaveSession,
        _report = report ?? _sentryReport;

  static final RestoreKeyService instance = RestoreKeyService();

  final RestoreKeyNative _native;
  final RestoreApi _api;
  final bool Function() _isAndroid;
  final String? Function() _uid;
  final String? Function() _token;
  final void Function(Map<String, dynamic>) _saveSession;
  final void Function(String, String) _report;

  /// Сколько ждать входа ключом на старте, прежде чем показать обычный экран.
  final Duration restoreBudget;

  /// Сервер ответил 404: ключи выключены до следующего запуска.
  bool _off = false;

  /// Для этого аккаунта ключ в этом запуске уже проверен или заведён.
  String? _keyedFor;

  Future<void>? _ensuring;
  Future<void>? _forgetting;
  bool _triedRestore = false;
  StreamSubscription<AuthStoreEvent>? _auth;

  /// Следить за входами: после любого входа (паролем, Google, Apple, сброс
  /// через партнёра, смена пароля) завести ключ. Звать один раз при запуске.
  void bind() {
    if (!_isAndroid() || _auth != null) return;
    final store = PocketBaseService().pb.authStore;
    _auth = store.onChange.listen((e) {
      if (e.token.isEmpty) return;
      // Пауза: вход ещё дописывает профиль, ключ подождёт.
      Timer(const Duration(seconds: 3), () => unawaited(ensureKey()));
    });
    // Сессия поднялась из прошлого запуска: заводим ключ, когда стартовая
    // суета уляжется, а не в первые секунды.
    if (store.isValid) Timer(const Duration(seconds: 20), () => unawaited(ensureKey()));
  }

  /// Ключ для текущего аккаунта: есть и жив на сервере — ничего не делаем,
  /// нет, погашен (смена пароля) или чужой — заводим новый. Раз за запуск.
  Future<void> ensureKey() {
    final uid = _uid();
    if (!_isAndroid() || _off || uid == null || uid.isEmpty || _keyedFor == uid) {
      return Future.value();
    }
    return _ensuring ??= _ensure(uid).whenComplete(() => _ensuring = null);
  }

  Future<void> _ensure(String uid) async {
    try {
      final forgetting = _forgetting;
      if (forgetting != null) await forgetting;
      if (!await _native.supported()) {
        _keyedFor = uid;
        return;
      }
      final mark = await _native.marker();
      if (mark != null && mark.uid == uid && mark.credId.isNotEmpty) {
        final st = await _api('/api/restore-key/status', {'credId': mark.credId});
        if (st['alive'] == true) {
          _keyedFor = uid;
          return;
        }
      } else if (mark != null) {
        // Ключ прошлого аккаунта: на телефоне он один, новый заменит его, но
        // отметку и сам ключ снимаем явно. Отзыв на сервере — при выходе
        // (forget), токена прошлого аккаунта здесь уже нет.
        await _native.clear();
      }
      if (_uid() != uid) return;
      final options = await _api('/api/restore-key/register-options', const {});
      final made = await _native.ensure(jsonEncode(options));
      if (made.error != null) {
        _report('create', made.error!);
        return;
      }
      final saved = await _api('/api/restore-key/register', {'response': made.response});
      final credId = saved['credId'];
      if (credId is! String || credId.isEmpty || _uid() != uid) return;
      await _native.markCreated(uid, credId);
      _keyedFor = uid;
    } on RestoreOff {
      _off = true;
    } on RestoreBusy {
      return;
    } catch (e) {
      _report('ensure', e.toString());
    }
  }

  /// Вход ключом на новом телефоне. Только если сессии нет и на телефоне нет
  /// отметки (с отметкой это прежний телефон, человек вышел сам). Не дольше
  /// [restoreBudget]; опоздавший ответ сессию не трогает.
  Future<bool> tryRestore() async {
    if (!_isAndroid() || _off || _triedRestore) return false;
    final uid = _uid();
    if (uid != null && uid.isNotEmpty) return false;
    _triedRestore = true;
    var gaveUp = false;
    try {
      return await _restore(() => gaveUp).timeout(restoreBudget, onTimeout: () {
        gaveUp = true;
        return false;
      });
    } catch (e) {
      _report('restore', e.toString());
      return false;
    }
  }

  Future<bool> _restore(bool Function() gaveUp) async {
    try {
      if (!await _native.supported()) return false;
      if (await _native.marker() != null) return false;
      final options = await _api('/api/restore-key/login-options', const {});
      final signed = await _native.restore(jsonEncode(options), timeoutMs: restoreBudget.inMilliseconds);
      if (signed.error != null) {
        // Ключа нет — обычное дело для каждого, кто просто не вошёл.
        if (!signed.error!.contains('NO_CREDENTIAL')) _report('get', signed.error!);
        return false;
      }
      final res = await _api('/api/restore-key/login', {'response': signed.response});
      final record = res['record'];
      if (gaveUp() || res['token'] is! String || record is! Map) return false;
      _saveSession(res);
      final uid = record['id'] as String? ?? '';
      final credId = (jsonDecode(signed.response!) as Map)['id'] as String? ?? '';
      if (uid.isNotEmpty && credId.isNotEmpty) {
        await _native.markCreated(uid, credId);
        _keyedFor = uid;
      }
      _report('restored', 'ok');
      return true;
    } on RestoreOff {
      _off = true;
      return false;
    } on RestoreBusy {
      return false;
    }
  }

  /// Выход из аккаунта: ключ гасим на сервере и стираем с телефона, иначе
  /// новый телефон открыл бы аккаунт, из которого человек вышел. Токен
  /// берётся сразу: выход сотрёт сессию следом за вызовом.
  Future<void> forget() {
    if (!_isAndroid()) return Future.value();
    final token = _token();
    _keyedFor = null;
    final previous = _forgetting;
    late final Future<void> job;
    job = () async {
      if (previous != null) await previous;
      try {
        final mark = await _native.marker();
        if (!_off && mark != null && mark.credId.isNotEmpty && token != null && token.isNotEmpty) {
          await _api('/api/restore-key/revoke', {'credId': mark.credId}, token: token)
              .timeout(const Duration(seconds: 5));
        }
      } on RestoreOff {
        _off = true;
      } catch (e) {
        _report('revoke', e.toString());
      }
      try {
        await _native.clear();
      } catch (e) {
        _report('clear', e.toString());
      }
    }()
        .whenComplete(() {
      if (identical(_forgetting, job)) _forgetting = null;
    });
    _forgetting = job;
    return job;
  }
}

/// Метка в prefs: агент резервной копии вошёл ключом до первого запуска,
/// приложению осталось заполнить профиль (`RestoreBackupAgent.kt`).
const String kRestoreAdoptPref = 'restore_adopt';

/// Вызов сервера: путь, тело, токен (null — текущей сессии). 404 — [RestoreOff].
typedef RestoreApi = Future<Map<String, dynamic>> Function(
  String path,
  Map<String, dynamic> body, {
  String? token,
});

/// Сервер выключил ключи (`/opt/hotpath/restore.off`).
class RestoreOff implements Exception {
  const RestoreOff();
}

/// 429: с этого адреса много запросов. За одним адресом оператора сидят
/// тысячи людей, это не поломка — молча, без Bugsink, следующий запуск.
class RestoreBusy implements Exception {
  const RestoreBusy();
}

@immutable
class RestoreMark {
  const RestoreMark(this.uid, this.credId);
  final String uid;
  final String credId;

  @override
  bool operator ==(Object other) => other is RestoreMark && other.uid == uid && other.credId == credId;

  @override
  int get hashCode => Object.hash(uid, credId);

  @override
  String toString() => 'RestoreMark($uid, $credId)';
}

/// Ответ телефона: строка для сервера или тип отказа.
class RestoreReply {
  const RestoreReply.ok(String this.response) : error = null;
  const RestoreReply.fail(String this.error) : response = null;
  final String? response;
  final String? error;

  factory RestoreReply.fromMap(Object? raw) {
    final m = raw is Map ? raw : const {};
    final response = m['response'];
    if (response is String && response.isNotEmpty) return RestoreReply.ok(response);
    return RestoreReply.fail((m['error'] as String?) ?? 'empty');
  }
}

/// Телефонная сторона (`android/.../restore/RestoreKeyBridge.kt`).
abstract class RestoreKeyNative {
  Future<bool> supported();
  Future<RestoreMark?> marker();
  Future<void> markCreated(String uid, String credId);
  Future<RestoreReply> ensure(String optionsJson);
  Future<RestoreReply> restore(String optionsJson, {int timeoutMs});
  Future<void> clear();
}

class RestoreKeyChannel implements RestoreKeyNative {
  const RestoreKeyChannel();

  static const _channel = MethodChannel('love_app/restore_key');

  @override
  Future<bool> supported() async => await _channel.invokeMethod<bool>('supported') ?? false;

  @override
  Future<RestoreMark?> marker() async {
    final m = await _channel.invokeMethod<Map<Object?, Object?>>('marker');
    final uid = m?['uid'];
    if (uid is! String || uid.isEmpty) return null;
    return RestoreMark(uid, (m?['credId'] as String?) ?? '');
  }

  @override
  Future<void> markCreated(String uid, String credId) =>
      _channel.invokeMethod<bool>('markCreated', {'uid': uid, 'credId': credId});

  @override
  Future<RestoreReply> ensure(String optionsJson) async =>
      RestoreReply.fromMap(await _channel.invokeMethod<Object?>('ensure', {'optionsJson': optionsJson}));

  @override
  Future<RestoreReply> restore(String optionsJson, {int timeoutMs = 4000}) async => RestoreReply.fromMap(
      await _channel.invokeMethod<Object?>('restore', {'optionsJson': optionsJson, 'timeoutMs': timeoutMs}));

  @override
  Future<void> clear() async {
    final r = await _channel.invokeMethod<Object?>('clear');
    if (r is Map && r['error'] is String) throw StateError(r['error'] as String);
  }
}

Future<Map<String, dynamic>> _pbApi(String path, Map<String, dynamic> body, {String? token}) async {
  try {
    final res = await PocketBaseService()
        .pb
        .send(path, method: 'POST', body: body, headers: {'Authorization': ?token})
        .timeout(const Duration(seconds: 10));
    return res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
  } on ClientException catch (e) {
    if (e.statusCode == 404) throw const RestoreOff();
    if (e.statusCode == 429) throw const RestoreBusy();
    rethrow;
  }
}

String? _pbToken() {
  final store = PocketBaseService().pb.authStore;
  return store.isValid ? store.token : null;
}

void _pbSaveSession(Map<String, dynamic> res) {
  PocketBaseService().pb.authStore.save(
        res['token'] as String,
        RecordModel.fromJson(Map<String, dynamic>.from(res['record'] as Map)),
      );
}

void _sentryReport(String what, String why) {
  debugPrint('RestoreKey $what: $why');
  unawaited(Sentry.captureMessage(
    'restore key $what: $why',
    level: what == 'restored' ? SentryLevel.info : SentryLevel.warning,
  ));
}
