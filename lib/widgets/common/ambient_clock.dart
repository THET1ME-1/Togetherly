import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Общие часы фоновых анимаций: 30 тиков в секунду на всё приложение.
///
/// 29.11.2026, замер на телефоне владельца (2510ERA8BG): неподвижная главная
/// давала 88 кадров в секунду, а внизу, где только лента фотографий, — 56.
/// Снег темы, телевизор и стенд сундука, Ту и качание ёлки держали каждый
/// свой `Ticker`, а работающий тикер просит кадр на каждом обновлении
/// экрана; кадр же целиком пересобирает экран, даже если сдвинулась одна
/// снежинка. Поток рисования был занят на 60% в покое, и любое действие
/// (открыть ёлку, сундук) роняло кадры.
///
/// Фоновые петли (то, что крутится само, без касания) идут от этих часов:
/// тик раз в 33,3 мс — ровно 4, 3 и 2 обновления экрана на 120, 90 и 60 Гц.
/// Все такие анимации обновляются в одном кадре, и в покое кадров не больше
/// 30 в секунду. Отклик на касание (листание, переходы, полёт Ту) остаётся
/// на обычных тикерах и полной частоте.
///
/// Часы стоят, когда тикать некому (все анимации остановлены или
/// заглушены — экран под другим, `TickerMode`) и пока приложение свёрнуто.
class AmbientClock {
  AmbientClock._();

  static const Duration period = Duration(microseconds: 33333);

  static final Set<AmbientTicker> _tickers = {};
  static Timer? _timer;
  static final Stopwatch _since = Stopwatch()..start();
  static bool _paused = false;
  static AppLifecycleListener? _life;

  /// Моменты последних тиков (для проверки, что анимации тикают вместе).
  @visibleForTesting
  static final List<Duration> debugTicks = [];

  @visibleForTesting
  static bool get debugRunning => _timer != null;

  /// Источник времени; тесты подменяют его поддельным.
  @visibleForTesting
  static Duration Function() debugNow = _realNow;

  /// Секундомер, но не меньше, чем насчитали тики: в тестах Flutter время
  /// поддельное, секундомер стоит, а таймер тикает.
  static Duration _realNow() {
    final real = _since.elapsed;
    final counted = period * _ticks;
    return real > counted ? real : counted;
  }

  static int _ticks = 0;

  static Duration get _now => debugNow();

  /// Тесты: остановить часы и забыть все тикеры.
  @visibleForTesting
  static void debugReset() {
    _timer?.cancel();
    _timer = null;
    _tickers.clear();
    debugTicks.clear();
    debugNow = _realNow;
  }

  static void _update() {
    _listenLifecycle();
    final wanted = !_paused && _tickers.any((t) => t.isActive && !t.muted);
    if (wanted && _timer == null) {
      _timer = _aligned ? Timer(Duration.zero, _alignedTick) : Timer.periodic(period, _tick);
    } else if (!wanted && _timer != null) {
      _timer!.cancel();
      _timer = null;
    }
  }

  // ── тик по обновлениям экрана ──
  //
  // 29.11.2026, экран ёлки на телефоне 120 Гц: тик раз в 33,3 мс по таймеру
  // не совпадал с обновлениями экрана (раз в 8,3 мс), и кадр выходил то
  // через 25, то через 42 мс — снег, огонь и качание дёргались. Теперь тик
  // ставится на ровное число обновлений экрана от начала прошлого кадра
  // (4 на 120 Гц, 3 на 90, 2 на 60), таймер срабатывает за 0,6 обновления до
  // нужного, и кадр ложится ровно через 33,3 мс.

  /// Тесты Flutter: время поддельное, кадров без `pump` нет — там прежний
  /// таймер с ровным шагом.
  static final bool _aligned = !_inTest();

  static bool _inTest() {
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }

  /// Одно обновление экрана.
  static Duration _vsync() {
    try {
      final hz = WidgetsBinding.instance.platformDispatcher.views.first.display.refreshRate;
      if (hz >= 30 && hz <= 240) return Duration(microseconds: (1e6 / hz).round());
    } catch (_) {}
    return const Duration(microseconds: 16667);
  }

  static void _alignedTick() {
    _timer = null;
    if (_paused || !_tickers.any((t) => t.isActive && !t.muted)) return;
    _tick(null);
    // Начало кадра, который вызвал этот тик, — опора для следующего.
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      if (_timer != null || _paused || !_tickers.any((t) => t.isActive && !t.muted)) return;
      final v = _vsync();
      final n = math.max(1, (period.inMicroseconds / v.inMicroseconds).round());
      final wait = v * n - v * 0.6;
      _timer = Timer(wait, _alignedTick);
    });
  }

  static void _listenLifecycle() {
    if (_life != null) return;
    try {
      WidgetsBinding.instance;
    } catch (_) {
      return; // тесты без приложения
    }
    _life = AppLifecycleListener(onStateChange: (s) {
      _paused = s == AppLifecycleState.paused || s == AppLifecycleState.hidden || s == AppLifecycleState.detached;
      _update();
    });
  }

  static void _tick(Timer? _) {
    _ticks++;
    final now = _now;
    if (kDebugMode || kProfileMode) {
      debugTicks.add(now);
      if (debugTicks.length > 64) debugTicks.removeAt(0);
    }
    for (final t in _tickers.toList()) {
      if (t.isActive && !t.muted) t._fire(now);
    }
  }
}

/// Тикер от общих часов: тот же смысл, что у `Ticker` (`start`, `stop`,
/// время от старта), но тикает 30 раз в секунду вместе со всеми.
class AmbientTicker {
  AmbientTicker(this._onTick);

  final void Function(Duration elapsed) _onTick;
  Duration? _startedAt;
  bool _muted = false;
  bool _disposed = false;

  bool get isActive => _startedAt != null;
  bool get muted => _muted;

  /// Время от старта прямо сейчас; null — тикер стоит.
  Duration? get elapsed {
    final from = _startedAt;
    return from == null ? null : AmbientClock._now - from;
  }

  set muted(bool value) {
    if (value == _muted) return;
    _muted = value;
    AmbientClock._update();
  }

  void start() {
    assert(!_disposed);
    if (_startedAt != null) return;
    _startedAt = AmbientClock._now;
    AmbientClock._tickers.add(this);
    AmbientClock._update();
  }

  void stop() {
    if (_startedAt == null) return;
    _startedAt = null;
    AmbientClock._tickers.remove(this);
    AmbientClock._update();
  }

  void dispose() {
    stop();
    _disposed = true;
  }

  void _fire(Duration now) {
    final from = _startedAt;
    if (from == null) return;
    _onTick(now - from);
  }
}

/// Тикеры от общих часов для состояния виджета: глушатся вместе с экраном
/// (`TickerMode`), как обычные тикеры `TickerProviderStateMixin`.
mixin AmbientTickerMixin<T extends StatefulWidget> on State<T> {
  final List<AmbientTicker> _ambient = [];
  ValueListenable<TickerModeData>? _mode;

  AmbientTicker createAmbientTicker(void Function(Duration elapsed) onTick) {
    final t = AmbientTicker(onTick);
    _ambient.add(t);
    final mode = _mode;
    if (mode != null) t.muted = !mode.value.enabled;
    return t;
  }

  void _syncMuted() {
    final on = _mode?.value.enabled ?? true;
    for (final t in _ambient) {
      t.muted = !on;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mode = TickerMode.getValuesNotifier(context);
    if (!identical(mode, _mode)) {
      _mode?.removeListener(_syncMuted);
      _mode = mode..addListener(_syncMuted);
    }
    _syncMuted();
  }

  @override
  void dispose() {
    _mode?.removeListener(_syncMuted);
    for (final t in _ambient) {
      t.dispose();
    }
    super.dispose();
  }
}
