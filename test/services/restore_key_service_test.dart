import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/restore_key_service.dart';

/// Телефон с Credential Manager: ключ один, отметка в папке без копии.
class FakeNative implements RestoreKeyNative {
  bool supportedValue = true;
  RestoreMark? mark;
  String? deviceKeyFor;
  int created = 0;
  int cleared = 0;
  String? ensureError;
  String? restoreError;
  Duration restoreDelay = Duration.zero;
  String restoreCredId = 'cred-restored';

  @override
  Future<bool> supported() async => supportedValue;

  @override
  Future<RestoreMark?> marker() async => mark;

  @override
  Future<void> markCreated(String uid, String credId) async => mark = RestoreMark(uid, credId);

  @override
  Future<RestoreReply> ensure(String optionsJson) async {
    if (ensureError != null) return RestoreReply.fail(ensureError!);
    created++;
    final uid = utf8.decode(base64Url.decode(base64Url.normalize(
        (jsonDecode(optionsJson) as Map)['user']['id'] as String)));
    deviceKeyFor = uid;
    return RestoreReply.ok(jsonEncode({'id': 'cred-$created', 'for': uid}));
  }

  @override
  Future<RestoreReply> restore(String optionsJson, {int timeoutMs = 4000}) async {
    await Future<void>.delayed(restoreDelay);
    if (restoreError != null) return RestoreReply.fail(restoreError!);
    return RestoreReply.ok(jsonEncode({'id': restoreCredId, 'response': {'userHandle': 'x'}}));
  }

  @override
  Future<void> clear() async {
    cleared++;
    mark = null;
    deviceKeyFor = null;
  }
}

/// Сервер: живые ключи, отказ 404 при выключателе.
class FakeServer {
  final calls = <String>[];
  final alive = <String>{};
  final revoked = <String>[];
  final tokens = <String?>[];
  bool off = false;
  bool busy = false;
  String loginUid = 'rsle4cqiwbsnzwd';

  /// Текущая сессия приложения: без явного токена запрос идёт ею.
  String? Function() session = () => null;

  Future<Map<String, dynamic>> call(String path, Map<String, dynamic> body, {String? token}) async {
    calls.add(path);
    tokens.add(token);
    if (off) throw const RestoreOff();
    if (busy) throw const RestoreBusy();
    switch (path) {
      case '/api/restore-key/register-options':
        return {
          'challenge': 'c',
          'user': {'id': base64Url.encode(utf8.encode(token ?? session() ?? '')).replaceAll('=', '')},
        };
      case '/api/restore-key/register':
        final id = (jsonDecode(body['response'] as String) as Map)['id'] as String;
        alive.add(id);
        return {'credId': id};
      case '/api/restore-key/status':
        return {'alive': alive.contains(body['credId'])};
      case '/api/restore-key/revoke':
        revoked.add(body['credId'] as String);
        alive.remove(body['credId']);
        return {'revoked': 1};
      case '/api/restore-key/login-options':
        return {'challenge': 'l', 'allowCredentials': [], 'rpId': 'togetherly.day'};
      case '/api/restore-key/login':
        return {
          'token': 'tok-$loginUid',
          'record': {'id': loginUid, 'collectionName': 'users'},
        };
    }
    throw StateError('нет ручки $path');
  }
}

void main() {
  late FakeNative native;
  late FakeServer server;
  String? uid;
  Map<String, dynamic>? saved;
  final reports = <String>[];
  late RestoreKeyService svc;

  RestoreKeyService make({bool android = true, Duration budget = const Duration(seconds: 4)}) =>
      RestoreKeyService(
        native: native,
        api: server.call,
        isAndroid: () => android,
        uid: () => uid,
        // Токен в подделке — сам uid: сервер заводит ключ «на имя» токена.
        token: () => uid,
        saveSession: (res) => saved = res,
        report: (what, why) => reports.add('$what:$why'),
        restoreBudget: budget,
      );

  setUp(() {
    native = FakeNative();
    server = FakeServer()..session = () => uid;
    uid = 'rsle4cqiwbsnzwd';
    saved = null;
    reports.clear();
    svc = make();
  });

  test('ensure_creates_once_per_uid', () async {
    await svc.ensureKey();
    await svc.ensureKey();
    expect(native.created, 1);
    expect(native.mark, const RestoreMark('rsle4cqiwbsnzwd', 'cred-1'));
    expect(native.deviceKeyFor, 'rsle4cqiwbsnzwd');
    // Новый запуск: отметка есть, ключ жив — нового не заводим.
    final next = make();
    await next.ensureKey();
    expect(native.created, 1);
    expect(server.calls.where((c) => c.endsWith('/status')).length, 1);
  });

  test('ensure_recreates_when_server_revoked_key (смена пароля)', () async {
    await svc.ensureKey();
    server.alive.clear();
    await make().ensureKey();
    expect(native.created, 2);
    expect(native.mark!.credId, 'cred-2');
  });

  test('ensure_replaces_key_on_account_switch', () async {
    await svc.ensureKey();
    uid = 'um4wxw8bty59k87';
    await svc.ensureKey();
    expect(native.cleared, 1);
    expect(native.deviceKeyFor, 'um4wxw8bty59k87');
    expect(native.mark!.uid, 'um4wxw8bty59k87');
  });

  test('ensure_skipped_on_ios_and_old_android', () async {
    await make(android: false).ensureKey();
    native.supportedValue = false;
    await make().ensureKey();
    expect(server.calls, isEmpty);
    expect(native.created, 0);
  });

  test('ensure_failure_is_reported_and_retried_next_launch', () async {
    native.ensureError = 'androidx.credentials.TYPE_CREATE_INTERRUPTED';
    await svc.ensureKey();
    expect(native.mark, isNull);
    expect(reports.single, contains('TYPE_CREATE_INTERRUPTED'));
    native.ensureError = null;
    await make().ensureKey();
    expect(native.mark, isNotNull);
  });

  test('forget_clears_and_revokes', () async {
    await svc.ensureKey();
    await svc.forget();
    expect(server.revoked, ['cred-1']);
    expect(server.tokens.last, 'rsle4cqiwbsnzwd');
    expect(native.cleared, 1);
    expect(native.mark, isNull);
  });

  test('forget_takes_token_before_session_is_wiped', () async {
    await svc.ensureKey();
    final f = svc.forget();
    uid = null; // выход стёр сессию сразу после вызова
    await f;
    expect(server.revoked, ['cred-1']);
    expect(server.tokens.last, 'rsle4cqiwbsnzwd');
  });

  test('sign_in_right_after_sign_out_keeps_new_key', () async {
    await svc.ensureKey();
    final f = svc.forget();
    uid = 'um4wxw8bty59k87';
    await Future.wait([f, svc.ensureKey()]);
    expect(native.mark!.uid, 'um4wxw8bty59k87');
    expect(native.deviceKeyFor, 'um4wxw8bty59k87');
  });

  test('try_restore_saves_auth', () async {
    uid = null;
    expect(await svc.tryRestore(), isTrue);
    expect(saved!['token'], 'tok-rsle4cqiwbsnzwd');
    expect(native.mark, const RestoreMark('rsle4cqiwbsnzwd', 'cred-restored'));
    // Вошли ключом — заводить второй не нужно.
    uid = 'rsle4cqiwbsnzwd';
    server.alive.add('cred-restored');
    await svc.ensureKey();
    expect(native.created, 0);
  });

  test('try_restore_gives_up_after_budget', () async {
    uid = null;
    native.restoreDelay = const Duration(milliseconds: 300);
    final quick = make(budget: const Duration(milliseconds: 100));
    expect(await quick.tryRestore(), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    // Ответ пришёл после отказа — сессию не трогаем, экран уже выбран.
    expect(saved, isNull);
  });

  test('try_restore_skipped_when_marker_present', () async {
    native.mark = const RestoreMark('rsle4cqiwbsnzwd', 'cred-1');
    uid = null;
    expect(await svc.tryRestore(), isFalse);
    expect(server.calls, isEmpty);
  });

  test('try_restore_skipped_when_logged_in', () async {
    expect(await svc.tryRestore(), isFalse);
    expect(server.calls, isEmpty);
  });

  test('no_key_on_phone_is_silent', () async {
    uid = null;
    native.restoreError = 'androidx.credentials.TYPE_NO_CREDENTIAL';
    expect(await svc.tryRestore(), isFalse);
    expect(reports, isEmpty);
  });

  test('busy_server_is_silent (общий адрес оператора, 429)', () async {
    server.busy = true;
    uid = null;
    expect(await svc.tryRestore(), isFalse);
    expect(reports, isEmpty);
    uid = 'rsle4cqiwbsnzwd';
    await svc.ensureKey();
    expect(reports, isEmpty);
  });

  test('server_404_means_feature_off_no_retry_this_launch', () async {
    server.off = true;
    await svc.ensureKey();
    await svc.ensureKey();
    uid = null;
    expect(await svc.tryRestore(), isFalse);
    expect(server.calls.length, 1);
    expect(reports, isEmpty);
  });
}
