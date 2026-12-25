import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Поднять браузер системы до того, как он понадобится рекламе или столу
/// гадания (`WebStart.kt`). Иначе первый же из них держал главный поток почти
/// полсекунды. Звать можно сколько угодно: работа одна на запуск.
class WebStart {
  WebStart._();

  static const MethodChannel _channel = MethodChannel('love_app/web_start');
  static Future<void>? _started;

  static Future<void> ready() => _started ??= _start();

  static Future<void> _start() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>('start').timeout(const Duration(seconds: 8));
    } catch (e) {
      debugPrint('WebStart: заранее не поднялся — $e');
    }
  }
}
