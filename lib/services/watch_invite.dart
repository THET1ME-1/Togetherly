import 'package:flutter/foundation.dart';

import 'pocketbase_service.dart';

/// Чем кончился зов: ушёл, партнёра звали только что, не дошёл.
enum WatchInviteResult { sent, tooSoon, failed }

/// Зов в комнату совместного просмотра (TOG-123). Сервер —
/// `pb_hooks/watch_invite.pb.js`.
class WatchInvite {
  const WatchInvite({required this.groupId, this.src = '', this.title = '', this.name = ''});

  final String groupId;

  /// Ролик, который предлагают посмотреть; пусто — зовут просто в комнату.
  final String src;
  final String title;

  /// Кто зовёт — имя как есть, без склонения.
  final String name;

  /// Ответ `GET /api/watch/active`; null — партнёр сейчас не зовёт.
  static WatchInvite? parse(Object? raw, {required String groupId}) {
    if (raw is! Map || raw['active'] != true || groupId.isEmpty) return null;
    String text(String key) => '${raw[key] ?? ''}'.trim();
    return WatchInvite(groupId: groupId, src: text('src'), title: text('title'), name: text('name'));
  }

  static Future<WatchInviteResult> send(String groupId, {String src = '', String title = ''}) async {
    if (groupId.isEmpty) return WatchInviteResult.failed;
    try {
      final res = await PocketBaseService().pb.send<Map<String, dynamic>>(
        '/api/watch/invite',
        method: 'POST',
        body: {'group_id': groupId, 'src': src, 'title': title},
      ).timeout(const Duration(seconds: 8));
      return res['sent'] == true ? WatchInviteResult.sent : WatchInviteResult.tooSoon;
    } catch (e) {
      debugPrint('WatchInvite: зов не ушёл: $e');
      return WatchInviteResult.failed;
    }
  }

  /// Вышел из комнаты — зов больше не действует.
  static Future<void> stop(String groupId) async {
    if (groupId.isEmpty) return;
    try {
      await PocketBaseService().pb.send<Map<String, dynamic>>(
        '/api/watch/invite',
        method: 'POST',
        body: {'group_id': groupId, 'stop': true},
      ).timeout(const Duration(seconds: 8));
    } catch (_) {
      // Не дошло — зов сам погаснет через три часа.
    }
  }

  static Future<WatchInvite?> active(String groupId) async {
    if (groupId.isEmpty) return null;
    try {
      final res = await PocketBaseService()
          .pb
          .send<Map<String, dynamic>>('/api/watch/active', query: {'group_id': groupId})
          .timeout(const Duration(seconds: 8));
      return parse(res, groupId: groupId);
    } catch (_) {
      return null;
    }
  }
}
