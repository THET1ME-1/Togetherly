import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../pocketbase_service.dart';

/// Пределы вложений чата: вес файла и длина видео (скрепка, 12.12.2026).
///
/// Источник — сервер (`/api/chat/limits`, поле `app_config.chat_media`):
/// владелец меняет их без сборки. Телефон помнит последние в prefs и
/// спрашивает не чаще раза в час; без сети — последние известные или
/// предложенные владельцу 200 МБ и 10 минут.
class ChatLimits {
  ChatLimits._();
  static final ChatLimits instance = ChatLimits._();

  static const _prefsKey = 'chat_limits_v1';
  static const ChatLimitsValue fallback = ChatLimitsValue(fileMb: 200, videoMin: 10);

  ChatLimitsValue? _value;
  DateTime _askedAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<ChatLimitsValue> get() async {
    if (_value == null) {
      final saved = (await SharedPreferences.getInstance()).getString(_prefsKey);
      if (saved != null) _value = ChatLimitsValue.fromJson(jsonDecode(saved));
    }
    if (DateTime.now().difference(_askedAt) > const Duration(hours: 1)) {
      _askedAt = DateTime.now();
      try {
        final res = await PocketBaseService()
            .pb
            .send('/api/chat/limits')
            .timeout(const Duration(seconds: 8));
        if (res is Map) {
          _value = ChatLimitsValue.fromJson(res);
          await (await SharedPreferences.getInstance())
              .setString(_prefsKey, jsonEncode(_value!.toJson()));
        }
      } catch (e) {
        debugPrint('ChatLimits: $e');
      }
    }
    return _value ?? fallback;
  }
}

class ChatLimitsValue {
  const ChatLimitsValue({required this.fileMb, required this.videoMin});

  final int fileMb;
  final int videoMin;

  int get fileBytes => fileMb * 1024 * 1024;

  factory ChatLimitsValue.fromJson(Object? raw) {
    final m = raw is Map ? raw : const {};
    int v(String k, int d) {
      final x = m[k];
      return x is num && x > 0 ? x.toInt() : d;
    }

    return ChatLimitsValue(
      fileMb: v('file_mb', ChatLimits.fallback.fileMb),
      videoMin: v('video_min', ChatLimits.fallback.videoMin),
    );
  }

  Map<String, dynamic> toJson() => {'file_mb': fileMb, 'video_min': videoMin};
}
