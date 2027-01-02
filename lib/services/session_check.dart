import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

/// Что сервер ответил о входе приложения.
enum SessionVerdict {
  /// Сервер принял вход и продлил его.
  alive,

  /// Сервер вход отверг: сменили пароль, вышли везде, истёк срок.
  dead,

  /// Сеть не дала ответа, судить не о чем.
  unknown,
}

/// Спрашивает сервер, жив ли вход, и помнит отказ.
///
/// Мёртвый вход телефон сам не видит: срок в токене ещё не вышел, а сервер его
/// уже не принимает. За двое суток на 02.01.2027 с 260 адресов ушло 24 тысячи
/// заведомо отвергнутых продлений — канал событий переспрашивал каждые полминуты,
/// — а загрузка фото с таким входом отвечала невнятным «не удалось». Отказ
/// запоминается вместе с токеном: новый вход проверяется сразу.
class SessionCheck {
  SessionCheck({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static final SessionCheck instance = SessionCheck();

  /// Столько не переспрашиваем об отвергнутом токене.
  static const Duration deadFor = Duration(minutes: 10);

  final DateTime Function() _now;

  /// Отвергнутый токен, пока он в ходу: главная по нему просит новый пароль.
  final ValueNotifier<String?> dead = ValueNotifier(null);

  String? _deadToken;
  DateTime? _deadAt;
  Future<SessionVerdict>? _running;

  Future<SessionVerdict> ask(PocketBase pb) {
    final token = pb.authStore.token;
    if (token.isEmpty) return Future.value(SessionVerdict.dead);
    final at = _deadAt;
    if (token == _deadToken && at != null && _now().difference(at) < deadFor) {
      return Future.value(SessionVerdict.dead);
    }
    return _running ??= _ask(pb, token).whenComplete(() => _running = null);
  }

  Future<SessionVerdict> _ask(PocketBase pb, String token) async {
    try {
      await pb.collection('users').authRefresh().timeout(const Duration(seconds: 8));
      dead.value = null;
      return SessionVerdict.alive;
    } on ClientException catch (e) {
      if (e.statusCode != 401) return SessionVerdict.unknown;
      _deadToken = token;
      _deadAt = _now();
      dead.value = token;
      return SessionVerdict.dead;
    } catch (_) {
      return SessionVerdict.unknown;
    }
  }
}

/// Отказ, за которым может стоять мёртвый вход. Правило доступа PocketBase
/// отвечает на запись без входа не 401, а 400 с пустым `data`; у настоящей
/// ошибки поля там названо поле.
bool looksLikeDeadSession(Object error) {
  if (error is! ClientException) return false;
  if (error.statusCode == 401) return true;
  final data = error.response['data'];
  return error.statusCode == 400 &&
      error.response['message'] == 'Failed to create record.' &&
      (data is! Map || data.isEmpty);
}
