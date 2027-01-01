import 'package:shared_preferences/shared_preferences.dart';

/// Точки на карте, которые человек велел убрать, а сервер ещё не убрал.
///
/// Раньше удаление пробовали один раз: геопозицию выключили без сети — и у
/// партнёра оставалась последняя точка, хотя человек думал, что скрылся
/// (отчёт о безопасности 01.01.2027). Просьба живёт в prefs, переживает
/// закрытие приложения и повторяется, пока сервер не подтвердит.
class LiveClearQueue {
  LiveClearQueue(this._clear);

  /// Удалить точку `(канал, чья)`; `true` — на сервере её больше нет.
  final Future<bool> Function(String channel, String uid) _clear;

  static const _key = 'live_clear_pending';
  Future<void> _tail = Future.value();

  /// По одному: запись и повтор не должны затирать список друг другу.
  Future<T> _turn<T>(Future<T> Function() job) {
    final done = _tail.then((_) => job());
    _tail = done.then((_) {}, onError: (_) {});
    return done;
  }

  static String _row(String channel, String uid) => '$channel|$uid';

  Future<List<String>> _read() async => (await SharedPreferences.getInstance()).getStringList(_key) ?? const [];

  Future<void> _write(List<String> rows) async {
    final p = await SharedPreferences.getInstance();
    rows.isEmpty ? await p.remove(_key) : await p.setStringList(_key, rows);
  }

  /// Записать просьбу и сразу попробовать.
  Future<bool> add(String channel, String uid) async {
    if (channel.isEmpty || uid.isEmpty) return true;
    await _turn(() async => _write({...await _read(), _row(channel, uid)}.toList()));
    return flush(uid);
  }

  /// Человек снова делится местом: старая просьба убрала бы живую точку.
  Future<void> forget(String channel, String uid) =>
      _turn(() async => _write((await _read()).where((r) => r != _row(channel, uid)).toList()));

  /// Повторить всё, что осталось у [uid]. `true` — убирать больше нечего.
  /// Чужие просьбы (сменили аккаунт) ждут своего хозяина: удалить их может
  /// только он.
  Future<bool> flush(String uid) => _turn(() async {
        if (uid.isEmpty) return false;
        final left = <String>[];
        var mine = true;
        for (final r in await _read()) {
          final i = r.lastIndexOf('|');
          final own = i > 0 && r.substring(i + 1) == uid;
          if (own && await _clear(r.substring(0, i), uid)) continue;
          if (own) mine = false;
          left.add(r);
        }
        await _write(left);
        return mine;
      });
}
