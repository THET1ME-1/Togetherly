import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../dict_strings.dart' show trKey;

/// Фильм маленьким окном поверх других приложений (TOG-125) — мост к
/// `RoomPip.kt`. Только Android: на iPhone окошко есть у самого плеера, а
/// чужие плееры страницы туда не пускает система.
class RoomPip {
  RoomPip._();

  static const MethodChannel _channel = MethodChannel('love_app/room_pip');

  static bool get _here => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Можно ли сейчас свернуться в окошко и играет ли фильм.
  static Future<void> arm({required bool on, required bool playing}) async {
    if (!_here) return;
    try {
      await _channel.invokeMethod<bool>('arm', {
        'on': on,
        'playing': playing,
        'play': trKey('wl.playFilm'),
        'pause': trKey('wl.pauseFilm'),
      });
    } catch (_) {
      // Старая нативная часть или тест: окошка просто нет.
    }
  }

  /// Слушать окошко; без аргументов — перестать.
  static void listen({void Function(bool on)? onMode, VoidCallback? onToggle}) {
    if (!_here) return;
    _channel.setMethodCallHandler(onMode == null && onToggle == null
        ? null
        : (call) async {
            if (call.method == 'mode') onMode?.call(call.arguments == true);
            if (call.method == 'toggle') onToggle?.call();
            return null;
          });
  }
}
