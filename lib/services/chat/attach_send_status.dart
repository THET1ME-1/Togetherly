import 'package:flutter/foundation.dart';

/// Где сейчас отправка сообщения с вложениями.
enum AttachSendPhase {
  /// Сжатие и миниатюры.
  preparing,

  /// Файлы уходят на сервер.
  uploading,

  /// Всё отклонено (больше предела) — сообщение убрано.
  refused,
}

class AttachSendState {
  const AttachSendState(this.phase, this.progress, this.index, this.count);
  final AttachSendPhase phase;

  /// Доля всей отправки 0..1 — по ней идёт кольцо в пузыре.
  final double progress;

  /// Какое вложение сейчас в работе и сколько их всего: «1 из 3».
  final int index;
  final int count;
}

/// Как идёт отправка вложений, по id сообщения (скрепка, 12.12.2026).
///
/// Пишет очередь (`ChatMediaSender`), читает пузырь: кольцо загрузки идёт по
/// настоящим байтам. Нет записи — с сообщением сейчас никто не работает:
/// либо ушло, либо ждёт сети в очереди.
class AttachSendStatus extends ChangeNotifier {
  AttachSendStatus._();
  static final AttachSendStatus instance = AttachSendStatus._();

  final Map<String, AttachSendState> _states = {};

  AttachSendState? of(String messageId) => _states[messageId];

  void set(String messageId, AttachSendState state) {
    final old = _states[messageId];
    // Байты загрузки приходят сотнями в секунду — перерисовываем пузырь
    // только при сдвиге хотя бы на полпроцента.
    if (old != null &&
        old.phase == state.phase &&
        old.index == state.index &&
        (old.progress - state.progress).abs() < 0.005) {
      return;
    }
    _states[messageId] = state;
    notifyListeners();
  }

  void clear(String messageId) {
    if (_states.remove(messageId) != null) notifyListeners();
  }
}
