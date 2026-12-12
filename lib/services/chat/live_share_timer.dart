import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// «Делиться, где я» из чата на 15 мин, час или 8 часов (скрепка, 12.12.2026).
///
/// Срок лежит в prefs и проверяется и по таймеру, и при каждой точке службы
/// места (`LiveLocationService._push`): приложение могут закрыть, а служба в
/// фоне продолжит слать — без проверки там доступ пережил бы срок.
/// Выключает доступ только тот таймер, который его и включил.
class LiveShareTimer {
  LiveShareTimer({required this.isOn, required this.turnOff, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  static const _untilKey = 'live_chat_until';
  static const _ownedKey = 'live_chat_owned';

  final bool Function() isOn;
  final Future<void> Function() turnOff;
  final DateTime Function() _clock;

  int until = 0;
  bool owned = false;
  Timer? _timer;

  int get _now => _clock().millisecondsSinceEpoch;
  bool get active => until > 0;
  bool get expired => active && _now >= until;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    until = p.getInt(_untilKey) ?? 0;
    owned = p.getBool(_ownedKey) ?? false;
    _schedule();
  }

  /// Начать или продлить. null — доступ к месту не дали.
  Future<int?> start(Duration d, {required Future<bool> Function() turnOn}) async {
    var mine = active && owned;
    if (!isOn()) {
      if (!await turnOn()) return null;
      mine = true;
    }
    until = _now + d.inMilliseconds;
    owned = mine;
    await _save();
    _schedule();
    return until;
  }

  /// «Остановить» в пузыре.
  Future<void> stop() async {
    final mine = owned;
    await _clear();
    if (mine && isOn()) await turnOff();
  }

  /// Срок вышел — выключить (если включали мы). true — срок кончился.
  Future<bool> check() async {
    if (!expired) return false;
    await stop();
    return true;
  }

  void _schedule() {
    _timer?.cancel();
    if (!active) return;
    final left = until - _now;
    _timer = Timer(Duration(milliseconds: left < 0 ? 0 : left), () => check());
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(_untilKey, until);
    await p.setBool(_ownedKey, owned);
  }

  Future<void> _clear() async {
    _timer?.cancel();
    _timer = null;
    until = 0;
    owned = false;
    final p = await SharedPreferences.getInstance();
    await p.remove(_untilKey);
    await p.remove(_ownedKey);
  }
}
