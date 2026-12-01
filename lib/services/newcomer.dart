import 'package:flutter/foundation.dart';

import 'pocketbase_service.dart';

/// Сколько аккаунт считается новым: столько дней ему показываются подсказки.
const Duration kNewcomerWindow = Duration(days: 7);

/// Новичок ли аккаунт, заведённый в [created]. null — человек ещё не вошёл
/// (приветствие, регистрация): это всегда новичок.
///
/// Подсказки — только новым (01.12.2026, владелец: «бесят подсказки…
/// включение каждый раз после переустановки, только для новых пользователей
/// оставить»). Отметки «показано» живут на телефоне, и после переустановки
/// давний аккаунт проходил все подсказки заново.
bool isNewcomer(DateTime? created, DateTime now) =>
    created == null || now.difference(created) < kNewcomerWindow;

/// Вошедший сейчас — новичок или нет.
class Newcomer {
  Newcomer._();

  /// Дата регистрации для тестов; иначе берётся из профиля PocketBase.
  @visibleForTesting
  static DateTime? Function()? debugCreated;

  static bool get now {
    final override = debugCreated;
    final DateTime? created;
    if (override != null) {
      created = override();
    } else {
      Object? raw;
      try {
        final pb = PocketBaseService();
        raw = pb.userId == null ? null : pb.currentUser?.data['created'];
      } catch (_) {
        raw = null; // клиент ещё не поднят — человек не вошёл
      }
      created = raw is String ? DateTime.tryParse(raw.replaceFirst(' ', 'T')) : null;
    }
    return isNewcomer(created, DateTime.now());
  }
}
