import 'package:pocketbase/pocketbase.dart';

/// Пароль верный, но вход из новой страны: сервер прислал код на почту
/// (`pocketbase/pb_hooks/login_code.pb.js`) и ждёт его вместо выдачи сессии.
class LoginCodeRequired implements Exception {
  const LoginCodeRequired({required this.challenge, required this.email});

  /// Номер вопроса — отправляется вместе с кодом.
  final String challenge;

  /// Куда ушло письмо, со скрытым именем: `k***@mail.ru`.
  final String email;

  /// Ответ сервера на вход; null — это другая ошибка.
  static LoginCodeRequired? of(Object error) {
    if (error is LoginCodeRequired) return error;
    if (error is! ClientException || error.response['code'] != 'login_code') {
      return null;
    }
    final challenge = '${error.response['challenge'] ?? ''}';
    if (challenge.isEmpty) return null;
    return LoginCodeRequired(
      challenge: challenge,
      email: '${error.response['email'] ?? ''}',
    );
  }

  @override
  String toString() => 'LoginCodeRequired';
}
