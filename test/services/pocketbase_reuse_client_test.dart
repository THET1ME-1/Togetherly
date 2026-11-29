import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Клиент PocketBase держит постоянное соединение (29.11.2026).
///
/// Выборочный профиль запуска на телефоне владельца: первые 4 секунды
/// главный поток Android (на нём в этой версии Flutter работает Dart) был
/// занят в основном TLS-рукопожатиями (`_SecureFilterImpl._handshake`).
/// SDK PocketBase по умолчанию создаёт новый HTTP-клиент на каждый запрос —
/// новое соединение и новое рукопожатие, а при запуске запросов десятки.
void main() {
  test('PocketBase создаётся с общим HTTP-клиентом', () {
    final src = File('lib/services/pocketbase_service.dart').readAsStringSync();
    final create = RegExp(r'PocketBase\(\s*baseUrl[^;]*;').firstMatch(src)?.group(0) ?? '';
    expect(create, contains('reuseHTTPClient: true'));
  });
}
