import 'dart:io';

/// Выключатели для замеров на телефоне (29.11.2026): какая работа запуска
/// даёт пропуски кадров, проверяется её отключением, а не рейтингом профиля.
///
/// Действуют только в сборке с `--dart-define=PERF_ABLATE=true`; в обычной
/// [off] — константа `false`, и проверки вырезаются компилятором.
/// Список имён через пробел — в `/data/local/tmp/tg_ablate`
/// (`adb shell 'echo tree widgets > /data/local/tmp/tg_ablate'`, файл
/// `chmod 644`), читается один раз при запуске.
class PerfAblate {
  PerfAblate._();

  static const bool _enabled = bool.fromEnvironment('PERF_ABLATE');
  static Set<String>? _names;

  static bool off(String name) {
    if (!_enabled) return false;
    return (_names ??= _read()).contains(name);
  }

  static Set<String> _read() {
    try {
      return File('/data/local/tmp/tg_ablate').readAsStringSync().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toSet();
    } catch (_) {
      return const {};
    }
  }
}
