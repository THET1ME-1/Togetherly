import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' show Random;

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import '../utils/safe_launch.dart';

import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/login_methods.dart';
import '../models/partner_reset.dart';
import '../models/session_restore.dart';
import '../utils/auth_failure.dart';
import 'home_widget_service.dart';
import 'login_code.dart';
import 'pocketbase_service.dart';
import 'restore_key_service.dart';

/// Аутентификация через PocketBase (миграция Firebase→PB, Этап 6, слой Auth).
///
/// Заменяет Firebase Auth. Поддерживает:
///  • email/пароль (регистрация + вход) — работает сразу;
///  • Google OAuth2 (web-flow PB) — требует настройки провайдера `google` в
///    панели PocketBase (Client ID/Secret + redirect `…/api/oauth2-redirect`).
///
/// Идентичность в данных завязана на `users.id`: `author_uid`/`user_uid`/
/// `members[]` хранят его строкой. У мигрированных юзеров `id` = их прежний uid
/// (проставляется через override поля id при импорте, Этап 5), у НОВЫХ — обычный
/// авто-id PocketBase. Отдельного «uid»-поля нет — id и есть ключ.
class PbAuthService {
  PbAuthService._();
  static final PbAuthService instance = PbAuthService._();
  factory PbAuthService() => instance;

  final PocketBaseService _svc = PocketBaseService();
  PocketBase get _pb => _svc.pb;

  /// Коллекция аккаунтов.
  static const String _usersCol = 'users';

  /// «Мой uid» для слоя данных = `users.id`.
  String? get currentUid => _svc.userId;

  bool get isLoggedIn => _svc.isLoggedIn;

  /// Токен входа этого телефона.
  String get sessionToken => _pb.authStore.token;

  /// Регистрация по email/паролю. Создаёт запись в `users`, входит, проставляет
  /// `firebase_uid`. Возвращает запись профиля или null.
  Future<RecordModel?> signUpWithEmail({
    required String email,
    required String password,
    required String displayName,
  }) async {
    // Таймаут на сетевые вызовы: на iOS наблюдалась «бесконечная загрузка» —
    // если запрос повисал без таймаута, спиннер регистрации крутился вечно.
    // По таймауту бросаем → экран входа покажет ошибку (а не вечный спиннер).
    const netTimeout = Duration(seconds: 20);
    // Создание аккаунта тяжелее входа: сервер пишет запись и прогоняет свои
    // обработчики. В вечер 14.08.2026, когда людей набежало тридцать в минуту,
    // ответ шёл по двадцать пять секунд — клиент сдавался на двадцатой, а
    // аккаунт при этом создавался. Человек видел «Сервер не отвечает», жал
    // ещё раз и получал «почта занята»: 408 таких обрывов за десять минут.
    const createTimeout = Duration(seconds: 45);
    try {
      try {
        await _pb.collection(_usersCol).create(body: {
          'email': email,
          'password': password,
          'passwordConfirm': password,
          'name': displayName,
          'display_name': displayName,
          'emailVisibility': true,
        }).timeout(createTimeout);
      } on TimeoutException catch (timeout, stack) {
        // Ответа не дождались, но запись могла лечь. Проверяем это входом: если
        // пускает — регистрация состоялась, и пугать человека нечем.
        debugPrint('PbAuth: создание не ответило вовремя, проверяем входом');
        try {
          await _pb
              .collection(_usersCol)
              .authWithPassword(email, password)
              .timeout(netTimeout);
        } on ClientException catch (e) {
          // Вход не пустил: создание до сервера так и не дошло, аккаунта нет.
          // Это обрыв связи, а не неверная почта (TOG-16): отказ входа экран
          // регистрации показывал как «Некорректный email».
          if (AuthFailure.of(e) == AuthFailure.badCredentials) {
            Error.throwWithStackTrace(timeout, stack);
          }
          rethrow;
        }
        await _ensureProfile(displayName: displayName);
        return _svc.currentUser;
      } on ClientException catch (e, taken) {
        // «Почта занята» сразу после нашей же попытки — почти всегда наш
        // предыдущий запрос, который доехал до базы, но не вернулся. Пароль тот
        // же, поэтому пробуем войти; чужой аккаунт с этой почтой вход не пустит,
        // и человек увидит привычный разговор про занятую почту.
        if (AuthFailure.of(e) != AuthFailure.emailTaken) rethrow;
        debugPrint('PbAuth: почта занята, пробуем войти своим же паролем');
        try {
          await _pb
              .collection(_usersCol)
              .authWithPassword(email, password)
              .timeout(netTimeout);
        } on ClientException catch (login) {
          // Аккаунт свой, но вход просит код: экран предложит войти, код
          // спросит уже он.
          if (LoginCodeRequired.of(login) != null) {
            Error.throwWithStackTrace(e, taken);
          }
          // Вход не пустил — аккаунт чужой или заведён через Google без
          // пароля. Отдаём наружу «почта занята», а не отказ входа: его экран
          // показывал как «Некорректный email» (отзыв в Play 16.11.2026).
          if (AuthFailure.of(login) == AuthFailure.badCredentials) {
            Error.throwWithStackTrace(e, taken);
          }
          rethrow;
        }
        await _ensureProfile(displayName: displayName);
        return _svc.currentUser;
      }
      // Сразу входим (create не авторизует). Если сервер задумался, пробуем
      // ещё раз: аккаунт уже создан, и терять его из-за одной медленной минуты
      // нельзя — человек получал ошибку и уходил, а почта оставалась занятой.
      // За сутки таких обрывов 18.
      try {
        await _pb
            .collection(_usersCol)
            .authWithPassword(email, password)
            .timeout(netTimeout);
      } on TimeoutException {
        debugPrint('PbAuth: вход после регистрации не успел, пробуем ещё раз');
        await _pb
            .collection(_usersCol)
            .authWithPassword(email, password)
            .timeout(netTimeout);
      }
      await _ensureProfile(displayName: displayName);
      return _svc.currentUser;
    } on ClientException catch (e) {
      // Если пользователь уже создан (create прошёл), но authWithPassword
      // упал — выходим, чтобы не оставаться в частичном state.
      if (e.statusCode == 400 || e.statusCode == 403) {
        try { _svc.signOut(); } catch (_) {}
      }
      debugPrint('PbAuth.signUpWithEmail failed: $e');
      rethrow;
    } catch (e, st) {
      debugPrint('PbAuth.signUpWithEmail failed: $e');
      debugPrintStack(stackTrace: st);
      unawaited(Sentry.captureException(e, stackTrace: st, withScope: (s) {
        s.setExtra('reason', 'signUpWithEmail failed');
      }));
      rethrow;
    }
  }

  /// Вход по email/паролю.
  Future<RecordModel?> signInWithEmail({
    required String email,
    required String password,
  }) async {
    // Таймаут: на iOS «бесконечная загрузка» при повисшем без таймаута запросе.
    const netTimeout = Duration(seconds: 20);
    try {
      await _pb
          .collection(_usersCol)
          .authWithPassword(email, password)
          .timeout(netTimeout);
      await _ensureProfile();
      return _svc.currentUser;
    } catch (e, st) {
      // Пароль верный, но страна новая: ждём код из письма, это не ошибка.
      final ask = LoginCodeRequired.of(e);
      if (ask != null) throw ask;
      final cred = e is ClientException &&
          (e.statusCode == 400 || e.statusCode == 403);
      // Мигрированный из Firebase юзер: scrypt-хеш в PB не переносится, поэтому
      // первый вход паролем падает (cred-ошибка). «Мост» просит сервер проверить
      // пароль в Firebase Auth и, если верный, перенести его в PB → повторяем
      // вход. Ноль писем/сброса для основной массы юзеров (см. migrate_bridge).
      if (cred && await _tryFirebaseBridge(email, password)) {
        await _pb
            .collection(_usersCol)
            .authWithPassword(email, password)
            .timeout(netTimeout);
        await _ensureProfile();
        return _svc.currentUser;
      }
      debugPrint('PbAuth.signInWithEmail failed: $e');
      // Неверный пароль/почта (400/403) — пользовательская ошибка, не баг:
      // не шумим в Bugsink. Остальное (5xx, сеть, неожиданное) — репортим.
      if (!cred) {
        unawaited(Sentry.captureException(e, stackTrace: st, withScope: (s) {
          s.setExtra('reason', 'signInWithEmail failed');
        }));
      }
      rethrow;
    }
  }

  /// Код из письма при входе из новой страны. null — вошли, иначе причина:
  /// `wrong`, `expired`, `tries`, `network`.
  Future<String?> confirmLoginCode(LoginCodeRequired ask, String code) async {
    try {
      final res = await _pb.send(
        '/api/auth/login-code',
        method: 'POST',
        body: {'challenge': ask.challenge, 'code': code},
      ).timeout(const Duration(seconds: 20));
      final auth = RecordAuth.fromJson(Map<String, dynamic>.from(res as Map));
      _pb.authStore.save(auth.token, auth.record);
    } on ClientException catch (e) {
      final why = e.response['code'];
      return why == 'wrong' || why == 'expired' || why == 'tries'
          ? why as String
          : 'network';
    } catch (e) {
      debugPrint('PbAuth.confirmLoginCode failed: $e');
      return 'network';
    }
    try {
      await _ensureProfile();
    } catch (e) {
      // Сессия уже есть, профиль догрузится на главной.
      debugPrint('PbAuth.confirmLoginCode profile: $e');
    }
    return null;
  }

  /// «Мост» миграции паролей Firebase→PB: при первом входе мигрированного юзера
  /// (в PB ещё нет пароля) сервер (pb_hook `/api/migrate/verify-password`)
  /// проверяет email+пароль в Firebase Auth и при успехе записывает пароль в
  /// PB-запись. true → пароль перенесён, можно повторить authWithPassword.
  /// Никаких писем/сброса. См. pocketbase/pb_hooks/migrate_bridge.pb.js.
  Future<bool> _tryFirebaseBridge(String email, String password) async {
    try {
      final res = await _pb.send(
        '/api/migrate/verify-password',
        method: 'POST',
        body: {'email': email, 'password': password},
      ).timeout(const Duration(seconds: 15));
      return res is Map && res['ok'] == true;
    } catch (e) {
      debugPrint('PbAuth._tryFirebaseBridge failed: $e');
      return false;
    }
  }

  /// Универсальный OAuth2-вход (web-flow PocketBase): открывает страницу
  /// провайдера в in-app браузере, PB ловит редирект и возвращает сессию по
  /// realtime. [provider] — ключ провайдера в панели PB: `google` / `apple` /
  /// `yandex` / `vk` / `facebook`. Требует настроенного провайдера (Client
  /// ID/Secret + redirect `<host>/api/oauth2-redirect`).
  ///
  /// До входа Google (Android и iPhone) и Apple (iPhone) сперва идут
  /// системным окном, без страницы — см. [_trySystemSignIn]. Вошедший
  /// человек привязывает провайдера к своему аккаунту, это только страницей.
  Future<RecordModel?> signInWithOAuth2(String provider) async {
    if (!_pb.authStore.isValid) {
      final system = await _trySystemSignIn(provider);
      if (system.done) return system.user;
    }
    try {
      final auth = await _runOAuth2(provider);
      // Профиль из OAuth-меты (имя/аватар), если в записи ещё пусто.
      final meta = auth.meta;
      await _ensureProfile(
        displayName: meta['name']?.toString(),
        avatarUrl: meta['avatarUrl']?.toString() ?? meta['avatarURL']?.toString(),
      );
      return _svc.currentUser;
    } catch (e, st) {
      debugPrint('PbAuth.signInWithOAuth2($provider) failed: $e');
      debugPrintStack(stackTrace: st);
      unawaited(Sentry.captureException(e, stackTrace: st, withScope: (s) {
        s.setExtra('reason', 'signInWithOAuth2($provider) failed');
        s.level = SentryLevel.warning; // часть — отмена пользователем, не баг
      }));
      rethrow;
    }
  }

  /// Страница провайдера во встроенном браузере и обмен кода на сессию.
  ///
  /// Если человек уже вошёл, PocketBase привязывает провайдера к ЕГО аккаунту
  /// (токен уходит в запросе), а не ищет аккаунт по почте провайдера: на этом
  /// держится экран «Способы входа».
  Future<RecordAuth> _runOAuth2(String provider) async {
    final auth = await _pb.collection(_usersCol).authWithOAuth2(
        provider,
        (url) async {
          // In-app браузер держит приложение на переднем плане → realtime-
          // websocket OAuth-флоу PB выживает и сессия возвращается в приложение
          // (externalApplication уводил Flutter в фон → Completer висел).
          try {
            final opened =
                await safeLaunchUrl(url, mode: LaunchMode.inAppBrowserView);
            if (opened) return;
          } catch (e) {
            debugPrint('PbAuth: встроенный браузер не открыл страницу — $e');
          }
          // Встроенный браузер иногда возвращает провал загрузки страницы
          // провайдера: за сутки 59 таких обрывов против 31 удачного входа, и в
          // журнале сервера при этом одна ошибка — до нас дело не доходит.
          // Пробуем системным браузером: приложение уходит в фон, сокет живёт
          // недолго, но лучше один шанс, чем гарантированный отказ.
          debugPrint('PbAuth: повторяем вход системным браузером');
          await safeLaunchUrl(url, mode: LaunchMode.externalApplication);
        },
      );
    // OAuth завершён — закрыть in-app вьюху (iOS: SFSafariViewController;
    // Android Custom Tabs: no-op, фокус и так возвращается).
    try {
      await closeInAppWebView();
    } catch (_) {}
    return auth;
  }

  /// Способы входа этого аккаунта (`pb_hooks/login_methods.pb.js`).
  Future<LoginMethods> loadLoginMethods() async {
    final res = await _pb
        .send('/api/auth/methods')
        .timeout(const Duration(seconds: 20));
    return LoginMethods.fromJson(
      res is Map ? Map<String, dynamic>.from(res) : const {},
    );
  }

  /// Привязать провайдера к аккаунту, в который человек уже вошёл.
  ///
  /// Провайдер, привязанный к другому аккаунту, сервер не пускает
  /// (`linked_elsewhere`). Если сессия всё же сменилась на чужой аккаунт,
  /// возвращаем прежнюю: телефон не должен оказаться в чужом профиле.
  Future<void> linkProvider(String provider) async {
    final token = _pb.authStore.token;
    final before = _svc.currentUser;
    final auth = await _runOAuth2(provider);
    if (before != null && auth.record.id != before.id) {
      _pb.authStore.save(token, before);
      throw const LinkedElsewhere();
    }
  }

  /// Отвязать провайдера. Последний способ входа сервер не отдаёт (409 `last`).
  Future<void> unlinkProvider(String provider) async {
    await _pb
        .send('/api/auth/unlink', method: 'POST', body: {'provider': provider})
        .timeout(const Duration(seconds: 20));
  }

  /// Пароль для аккаунта, заведённого через провайдера: старого у него нет.
  /// Смена пароля гасит прежние токены, поэтому сервер отдаёт новую сессию.
  Future<void> setInitialPassword(String password) async {
    final res = await _pb
        .send(
          '/api/auth/set-password',
          method: 'POST',
          body: {'password': password},
        )
        .timeout(const Duration(seconds: 20));
    _saveSession(res);
  }

  /// Попросить код у партнёра. `partner` — код ушёл партнёру, `none` — пары
  /// нет (или такой почты), остаётся письмо.
  Future<String> requestPartnerReset(String email) async {
    final res = await _pb
        .send(
          '/api/auth/partner-reset/request',
          method: 'POST',
          body: {'email': email.trim()},
        )
        .timeout(const Duration(seconds: 20));
    return res is Map && res['via'] == 'partner' ? 'partner' : 'none';
  }

  /// Код с нового телефона. Верный код меняется на пропуск для нового пароля.
  Future<PartnerResetTicket> verifyPartnerCode(String email, String code) async {
    final res = await _pb
        .send(
          '/api/auth/partner-reset/verify',
          method: 'POST',
          body: {'email': email.trim(), 'code': code},
        )
        .timeout(const Duration(seconds: 20));
    return PartnerResetTicket.fromJson(
      res is Map ? Map<String, dynamic>.from(res) : const {},
    );
  }

  /// Новый пароль по пропуску — и сразу вход.
  Future<RecordModel?> completePartnerReset(
    String ticket,
    String password,
  ) async {
    final res = await _pb
        .send(
          '/api/auth/partner-reset/complete',
          method: 'POST',
          body: {'ticket': ticket, 'password': password},
        )
        .timeout(const Duration(seconds: 20));
    _saveSession(res);
    await _ensureProfile();
    return _svc.currentUser;
  }

  /// Код, который партнёр просит прямо сейчас. null — запроса нет.
  Future<PendingReset?> pendingPartnerReset() async {
    final res = await _pb
        .send('/api/auth/partner-reset/pending')
        .timeout(const Duration(seconds: 15));
    final p = res is Map ? res['pending'] : null;
    return PendingReset.fromJson(
      p is Map ? Map<String, dynamic>.from(p) : null,
    );
  }

  /// «Это не он»: код гаснет, хозяину аккаунта уходит предупреждение.
  Future<void> denyPartnerReset() async {
    await _pb
        .send('/api/auth/partner-reset/deny', method: 'POST')
        .timeout(const Duration(seconds: 15));
  }

  /// Меняют ли прямо сейчас пароль МОЕГО аккаунта. null — запроса нет.
  Future<OwnReset?> ownPartnerReset() async {
    final res = await _pb
        .send('/api/auth/partner-reset/own')
        .timeout(const Duration(seconds: 15));
    final p = res is Map ? res['pending'] : null;
    return OwnReset.fromJson(p is Map ? Map<String, dynamic>.from(p) : null);
  }

  /// «Это не я»: гаснут и код, и уже выданный пропуск на новый пароль.
  Future<void> cancelPartnerReset() async {
    await _pb
        .send('/api/auth/partner-reset/cancel', method: 'POST')
        .timeout(const Duration(seconds: 15));
  }

  /// Ответ вида «токен и запись» — в хранилище сессии.
  void _saveSession(Object? res) {
    if (res is! Map || res['token'] is! String || res['record'] is! Map) {
      throw StateError('сервер не отдал сессию: $res');
    }
    _pb.authStore.save(
      res['token'] as String,
      RecordModel.fromJson(Map<String, dynamic>.from(res['record'] as Map)),
    );
  }

  /// Вход через Google. Требует настроенного провайдера `google` в панели PB.
  Future<RecordModel?> signInWithGoogle() => signInWithOAuth2('google');

  /// Вход через Apple.
  ///
  /// На iPhone сперва системным диалогом (`ASAuthorizationController`), без
  /// всякой веб-страницы: через браузер вход отказывал у части людей — за сутки
  /// 77 обрывов загрузки `appleid.apple.com` против 33 удачных входов на 57
  /// разных телефонах, причём в журнале сервера за те же сутки одна ошибка.
  /// Если системный диалог не сложился (отмена не в счёт — она просто выходит),
  /// остаётся прежний путь через браузер: он хотя бы у части людей работает.
  Future<RecordModel?> signInWithApple() => signInWithOAuth2('apple');

  /// Веб-клиент Google: на него Android выписывает idToken, им же входит
  /// страница PocketBase, поэтому `sub` у человека один и тот же.
  static const String _googleWebClientId =
      '941141989934-tsglnvua139egis1oajaovb2sfgd81cf.apps.googleusercontent.com';

  /// Клиент Google для iPhone (схема возврата прописана в Info.plist).
  static const String _googleIosClientId =
      '941141989934-213e5lei669lppqe72lo1bnc7o6tsaqg.apps.googleusercontent.com';

  /// Вход системным окном, без страницы: Google на Android и iPhone, Apple на
  /// iPhone. [done] — вход завершён (вошёл или сам закрыл окно) и страница не
  /// нужна. Окно не сложилось по другой причине (нет сервисов Google, сервер
  /// не принял) — `done: false`, и вход идёт прежней страницей.
  Future<({bool done, RecordModel? user})> _trySystemSignIn(String provider) async {
    final google = provider == 'google' && (Platform.isAndroid || Platform.isIOS);
    final apple = provider == 'apple' && Platform.isIOS;
    if (!google && !apple) return (done: false, user: null);
    try {
      final user = google ? await _signInWithGoogleNative() : await _signInWithAppleNative();
      // null — человек сам закрыл окно Google: второй раз то же не показываем.
      return (done: true, user: user);
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) return (done: true, user: null);
      debugPrint('PbAuth: системный вход Apple не вышел (${e.code}) — $e');
    } on PlatformException catch (e) {
      if (e.code == GoogleSignIn.kSignInCanceledError) return (done: true, user: null);
      debugPrint('PbAuth: системный вход $provider не вышел (${e.code}) — $e');
      _reportSystemSignIn(provider, e, StackTrace.current);
    } catch (e, st) {
      debugPrint('PbAuth: системный вход $provider не вышел — $e');
      _reportSystemSignIn(provider, e, st);
    }
    return (done: false, user: null);
  }

  void _reportSystemSignIn(String provider, Object e, StackTrace st) {
    unawaited(Sentry.captureException(e, stackTrace: st, withScope: (s) {
      s.setExtra('reason', 'системный вход $provider сорвался, уходим на страницу');
      s.level = SentryLevel.warning;
    }));
  }

  /// Вход окном Google: idToken меняем на сессию PocketBase
  /// (`pb_hooks/google_native.pb.js`, подпись проверяет `apns_relay.py`).
  /// null — человек закрыл окно.
  Future<RecordModel?> _signInWithGoogleNative() async {
    final google = GoogleSignIn(
      scopes: const ['email', 'profile'],
      clientId: Platform.isIOS ? _googleIosClientId : null,
      serverClientId: _googleWebClientId,
    );
    // Прошлый выбор не запоминаем: у человека бывает несколько аккаунтов, и
    // без этого окно молча входило бы в прежний.
    try {
      await google.signOut();
    } catch (_) {}
    final account = await google.signIn();
    if (account == null) return null;
    final idToken = (await account.authentication).idToken;
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Google не отдал idToken');
    }

    final res = await _pb.send(
      '/api/google/native',
      method: 'POST',
      body: {'idToken': idToken},
    ).timeout(const Duration(seconds: 25));
    if (res is! Map || res['token'] == null || res['record'] == null) {
      throw StateError('сервер не отдал сессию: $res');
    }

    _pb.authStore.save(
      res['token'] as String,
      RecordModel.fromJson(Map<String, dynamic>.from(res['record'] as Map)),
    );
    final meta = res['meta'] is Map ? Map<String, dynamic>.from(res['meta'] as Map) : const <String, dynamic>{};
    await _ensureProfile(
      displayName: (meta['name'] as String?) ?? account.displayName,
      avatarUrl: (meta['avatarURL'] as String?) ?? account.photoUrl,
    );
    return _svc.currentUser;
  }

  /// Системный вход Apple: токен от Apple меняем на сессию PocketBase.
  ///
  /// Подпись токена проверяет сервер (`pb_hooks/apple_native.pb.js` через релей
  /// `apns_relay.py`: RS256 и ключи Apple в JSVM недоступны). Человека там
  /// находят по `sub`, поэтому те, кто раньше входил через браузер, попадают в
  /// свои прежние аккаунты, а не заводят вторые.
  Future<RecordModel?> _signInWithAppleNative() async {
    // Nonce привязывает токен к этой попытке входа: Apple положит его внутрь, а
    // сервер сверит. Внутрь кладём уже свёрнутое значение — так же требует Apple.
    final raw = List<int>.generate(32, (_) => Random.secure().nextInt(256));
    final nonce = sha256.convert(raw).toString();

    final credential = await SignInWithApple.getAppleIDCredential(
      scopes: const [
        AppleIDAuthorizationScopes.email,
        AppleIDAuthorizationScopes.fullName,
      ],
      nonce: nonce,
    );

    final identityToken = credential.identityToken;
    if (identityToken == null || identityToken.isEmpty) {
      throw StateError('Apple не отдал identityToken');
    }

    // Имя Apple присылает ОДИН раз, при первом входе: передаём сразу, иначе
    // профиль останется безымянным навсегда.
    final name = [credential.givenName, credential.familyName]
        .whereType<String>()
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .join(' ');

    final res = await _pb.send(
      '/api/apple/native',
      method: 'POST',
      body: {
        'identityToken': identityToken,
        'nonce': nonce,
        if (name.isNotEmpty) 'name': name,
      },
    ).timeout(const Duration(seconds: 25));

    if (res is! Map || res['token'] == null || res['record'] == null) {
      throw StateError('сервер не отдал сессию: $res');
    }

    _pb.authStore.save(
      res['token'] as String,
      RecordModel.fromJson(Map<String, dynamic>.from(res['record'] as Map)),
    );
    await _ensureProfile(displayName: name.isEmpty ? null : name);
    return _svc.currentUser;
  }

  /// Смена пароля вошедшим — без письма и без выхода из аккаунта.
  ///
  /// PocketBase требует текущий пароль (`oldPassword`) и после смены меняет
  /// `tokenKey`, то есть гасит ВСЕ выданные сессии, включая нашу. Поэтому
  /// сразу входим заново с новым паролем: иначе человек, сменивший пароль,
  /// оказывается выброшен на экран входа и решает, что что-то сломал.
  Future<void> changePassword({
    required String current,
    required String fresh,
  }) async {
    final uid = _svc.userId ?? '';
    final email = (currentProfile()?['email'] ?? '').toString();
    if (uid.isEmpty || email.isEmpty) {
      throw StateError('нет сессии для смены пароля');
    }
    await _pb.collection(_usersCol).update(uid, body: {
      'oldPassword': current,
      'password': fresh,
      'passwordConfirm': fresh,
    });
    await _pb.collection(_usersCol).authWithPassword(email, fresh);
  }

  /// Письмо для сброса пароля.
  ///
  /// Идёт через свой маршрут `/api/auth/password-reset` (хук
  /// `email_case.pb.js`): штатный `request-password-reset` ищет почту с
  /// точностью до буквы, и «Anna@gmail.com» с заглавной от клавиатуры не
  /// находил аккаунт «anna@gmail.com» — сервер отвечал «отправлено», а письмо
  /// не уходило (18.09.2026). Штатный путь остаётся запасным на случай сервера
  /// без маршрута.
  Future<void> sendPasswordReset(String email) async {
    try {
      try {
        await _pb.send(
          '/api/auth/password-reset',
          method: 'POST',
          body: {'email': email.trim()},
        );
        return;
      } on ClientException catch (e) {
        if (e.statusCode != 404) rethrow;
      }
      await _pb.collection(_usersCol).requestPasswordReset(email.trim());
    } catch (e) {
      debugPrint('PbAuth.sendPasswordReset failed: $e');
      rethrow;
    }
  }

  /// Профиль текущего юзера в формате camelCase — совместимо с прежним
  /// `FirebaseService.loadUserProfile` (чтобы экраны входа почти не менялись).
  /// null, если сессии нет. gender может быть null (новый OAuth-юзер до setup).
  Map<String, dynamic>? currentProfile() {
    final rec = _svc.currentUser;
    if (rec == null) return null;
    final d = rec.data;
    String s(dynamic v) => v is String ? v : '';
    final name =
        s(d['display_name']).isNotEmpty ? s(d['display_name']) : s(d['name']);
    return {
      'displayName': name,
      'email': s(d['email']).isNotEmpty ? s(d['email']) : (_svc.userEmail ?? ''),
      'gender': d['gender'],
      'avatarUrl': s(d['avatar_url']),
      // Togetherly+ — серверный флаг: подделать на устройстве нельзя, и он
      // переезжает вместе с аккаунтом на новый телефон.
      'plus': d['plus'] == true,
    };
  }

  int _profileRestoreAt = 0;
  Future<void>? _profileRestoreInflight;

  /// Дотягивает профиль, если сессия «полумёртвая»: токен живой, а записи нет.
  ///
  /// Правило и пауза между попытками — [needsProfileRestore] и
  /// [mayRetryProfileRestore] под тестами. Зовётся при старте и при каждом
  /// возврате в приложение: `signInSilently` бывает один раз за запуск, и его
  /// таймаут на медленной сети оставлял человека без имени и аватара до
  /// перезапуска.
  Future<void> ensureProfileLoaded() async {
    if (!needsProfileRestore(
      hasSession: _svc.isLoggedIn,
      recordId: _svc.currentUser?.id,
    )) {
      return;
    }
    final inflight = _profileRestoreInflight;
    if (inflight != null) return inflight;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!mayRetryProfileRestore(nowMs: now, lastTryMs: _profileRestoreAt)) {
      return;
    }
    _profileRestoreAt = now;
    final fut = () async {
      try {
        // authRefresh кладёт в стор и токен, и запись — то есть чинит ровно то,
        // чего не хватает. Отказ здесь не повод рвать сессию: 401/403 разберёт
        // [signInSilently] на следующем запуске, а сеть вернётся сама.
        await _pb
            .collection(_usersCol)
            .authRefresh()
            .timeout(const Duration(seconds: 8));
      } catch (e) {
        debugPrint('PbAuth.ensureProfileLoaded failed: $e');
      } finally {
        _profileRestoreInflight = null;
      }
    }();
    _profileRestoreInflight = fut;
    return fut;
  }

  /// «Тихий вход» — сессия уже персистится в authStore (SharedPreferences).
  /// Если валидна, освежаем токен; иначе возвращаем null.
  Future<RecordModel?> signInSilently() async {
    if (!_svc.isLoggedIn) return null;
    try {
      // Таймаут: на перегруженном/медленном сервере authRefresh мог висеть очень
      // долго. По таймауту бросаем — это НЕ 401/403, значит ниже трактуется как
      // транзиент: валидная сессия сохраняется, запросы продолжают слать токен.
      await _pb
          .collection(_usersCol)
          .authRefresh()
          .timeout(const Duration(seconds: 8));
    } catch (e, st) {
      // КЛЮЧЕВОЕ: выходим (рвём persisted-сессию) ТОЛЬКО при реальной ошибке
      // авторизации — токен отозван/протух/невалиден (401/403). Транзиентные
      // сбои (нет сети, таймаут, DNS, 5xx, captive-portal на старте) НЕ должны
      // уничтожать ещё валидную сессию: иначе один сетевой «чих» при запуске
      // молча разлогинивает, и приложение каждый раз стартует БЕЗ токена —
      // groups GET → 404 (правило viewRule), coins → 401, таймер 0, синка нет —
      // до ручного перелогина. Это и есть «всё сбросилось». При транзиентном
      // сбое держим текущий токен: он всё ещё валиден, запросы продолжат его
      // слать и заработают, как только вернётся связь.
      final isAuthError = e is ClientException &&
          (e.statusCode == 401 || e.statusCode == 403);
      debugPrint(
          'PbAuth.authRefresh failed (authError=$isAuthError): $e');
      if (isAuthError) {
        unawaited(Sentry.captureException(e, stackTrace: st, withScope: (s) {
          s.setExtra('reason', 'authRefresh 401/403 → sign-out');
          s.level = SentryLevel.warning;
        }));
        _svc.signOut();
        return null;
      }
      // Транзиент — сессию сохраняем как есть.
      return _svc.isLoggedIn ? _svc.currentUser : null;
    }
    return _svc.isLoggedIn ? _svc.currentUser : null;
  }

  /// Выход: рвём сессию и стираем данные виджетов рабочего стола.
  ///
  /// Виджеты хранят фото и подписи пары в общем хранилище устройства, и без
  /// очистки они остаются висеть на столе после смены аккаунта — человек с
  /// двумя аккаунтами видел в новой паре фото из прежней (14.08.2026).
  void signOut() {
    // Ключ восстановления гасим до выхода: ему нужен ещё живой токен, иначе
    // новый телефон открыл бы аккаунт, из которого человек вышел.
    unawaited(RestoreKeyService.instance.forget());
    _svc.signOut();
    unawaited(HomeWidgetService.instance.wipeWidgetData());
  }

  /// Дозаполняет имя/аватар в профиле, если там пусто (id юзер не трогает —
  /// им управляет PocketBase). Патчит только недостающее.
  Future<void> _ensureProfile({String? displayName, String? avatarUrl}) async {
    final rec = _svc.currentUser;
    if (rec == null) return;
    final patch = <String, dynamic>{};

    final curName = rec.data['display_name'];
    if ((curName is! String || curName.isEmpty) &&
        displayName != null &&
        displayName.isNotEmpty) {
      patch['display_name'] = displayName;
    }
    final curAvatar = rec.data['avatar_url'];
    if ((curAvatar is! String || curAvatar.isEmpty) &&
        avatarUrl != null &&
        avatarUrl.isNotEmpty) {
      patch['avatar_url'] = avatarUrl;
    }
    if (patch.isEmpty) return;
    try {
      final updated = await _pb.collection(_usersCol).update(rec.id, body: patch);
      // AUTH-8: update() возвращает свежую запись, но НЕ трогает authStore.record,
      // поэтому _svc.currentUser/currentProfile() продолжали отдавать старые
      // имя/аватар до следующего authRefresh. Кладём обновлённую запись в стор с
      // тем же токеном — профиль становится актуальным сразу.
      _pb.authStore.save(_pb.authStore.token, updated);
    } catch (e) {
      // AUTH-3: глотание здесь НАМЕРЕННОЕ — дозаполнение имени/аватара это
      // best-effort обогащение, и сбой патча (напр. сетевой) не должен ронять
      // успешный вход. Профиль до-патчится при следующем входе (_ensureProfile
      // вызывается каждый раз). Ошибка видна в debug-логе.
      debugPrint('PbAuth._ensureProfile patch failed (best-effort, ignored): $e');
    }
  }
}
