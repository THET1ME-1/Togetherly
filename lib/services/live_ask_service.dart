import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import 'pocketbase_service.dart';

/// Чем кончилась просьба показать место.
enum LiveAskResult { sent, tooSoon, failed }

/// «Попросить» на «Где мы»: партнёр не делится местом, ему уходит просьба —
/// событие в канал пары и пуш, если его нет в приложении. Сервер пускает не
/// чаще раза в 30 минут на пару (`/api/group/live-ask`, hotpath).
class LiveAskService {
  LiveAskService._();
  static final LiveAskService instance = LiveAskService._();

  /// Подмена запроса в тестах.
  @visibleForTesting
  Future<void> Function(String groupId)? debugSend;

  Future<LiveAskResult> ask(String groupId) async {
    if (groupId.isEmpty) return LiveAskResult.failed;
    try {
      await (debugSend ??
          (g) => PocketBaseService().pb.send('/api/group/live-ask', method: 'POST', body: {'groupId': g}))(groupId);
      return LiveAskResult.sent;
    } on ClientException catch (e) {
      if (e.statusCode == 429) return LiveAskResult.tooSoon;
      debugPrint('LiveAskService.ask: $e');
      return LiveAskResult.failed;
    } catch (e) {
      debugPrint('LiveAskService.ask: $e');
      return LiveAskResult.failed;
    }
  }
}
