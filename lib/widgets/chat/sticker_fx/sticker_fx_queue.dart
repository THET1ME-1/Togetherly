import 'dart:async';

import 'package:flutter/foundation.dart';

/// Очередь эффектов стикеров (25.12.2026): оба скинули стикеры разом — они
/// играют друг за другом. Раньше второй, пришедший во время первого, не играл
/// вовсе, а пришедший, пока первый готовился, обрывал его.
///
/// Сами играют по времени отправки, видимые — раньше тех, что выше экрана.
/// Касание — сразу: играющий обрывается, а не успевший начаться
/// возвращается в очередь. Не показавшийся (до него не долистали) ждёт
/// [retryMissed].
class StickerFxQueue {
  StickerFxQueue({required this.start, required this.cancel, required this.onScreen, required this.playing});

  /// Начать эффект сообщения; `true` — пошёл, [playing] уже его.
  final Future<bool> Function(String id, {required bool auto}) start;

  /// Оборвать то, что играет или готовится.
  final VoidCallback cancel;

  /// Стикер сообщения сейчас целиком в ленте.
  final bool Function(String id) onScreen;
  final ValueListenable<String?> playing;

  final List<_Item> _waiting = [];
  final Map<String, _Item> _missed = {};
  _Item? _now;
  bool _running = false;
  bool _disposed = false;

  /// Эффект сыграет сам, когда дойдёт очередь. [ts] — время сообщения.
  void add(String id, int ts) {
    if (_disposed || _now?.id == id || _waiting.any((e) => e.id == id)) return;
    _missed.remove(id);
    _waiting.add(_Item(id, ts));
    _run();
  }

  /// Человек коснулся стикера: он играет сейчас.
  void tap(String id) {
    if (_disposed || _now?.id == id) return;
    _missed.remove(id);
    _waiting.removeWhere((e) => e.id == id);
    _waiting.insert(0, _Item(id, 0, tapped: true));
    final now = _now;
    if (now != null) {
      now.interrupted = true;
      cancel();
    }
    _run();
  }

  /// Ленту листнули: не показавшиеся раньше и видимые теперь — играют.
  void retryMissed() {
    for (final e in _missed.values.where((e) => onScreen(e.id)).toList()) {
      add(e.id, e.ts);
    }
  }

  _Item _next() {
    final tapped = _waiting.where((e) => e.tapped).firstOrNull;
    if (tapped != null) return tapped;
    final seen = _waiting.where((e) => onScreen(e.id)).toList();
    return (seen.isEmpty ? _waiting : seen).reduce((a, b) => b.ts < a.ts ? b : a);
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    while (_waiting.isNotEmpty && !_disposed) {
      final item = _next();
      _waiting.remove(item);
      _now = item;
      var ok = false;
      try {
        ok = await start(item.id, auto: !item.tapped);
      } catch (e) {
        debugPrint('StickerFxQueue: $e');
      }
      if (ok) {
        await _finished(item.id);
      } else if (!item.tapped) {
        item.interrupted ? _waiting.add(_Item(item.id, item.ts)) : _missed[item.id] = item;
      }
      _now = null;
    }
    _running = false;
  }

  Future<void> _finished(String id) async {
    if (playing.value != id || _disposed) return;
    final done = Completer<void>();
    void watch() {
      if (playing.value != id && !done.isCompleted) done.complete();
    }

    playing.addListener(watch);
    await done.future;
    playing.removeListener(watch);
  }

  void dispose() {
    _disposed = true;
    _waiting.clear();
    _missed.clear();
  }
}

class _Item {
  _Item(this.id, this.ts, {this.tapped = false});

  final String id;
  final int ts;
  final bool tapped;
  bool interrupted = false;
}
