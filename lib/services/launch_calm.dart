import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Вход в приложение без рывков: тяжёлое ждёт, пока человек не листает.
///
/// На входе разом стартовали реклама со своим браузером, стол гадания с ещё
/// одним, картинки виджетов рабочего стола и расписание уведомлений. Каждое
/// занимает главный поток или видеокарту, и главная рвалась секунд десять,
/// ровно когда её листают (владелец, 25.12.2026). Ничего из этого на экране не
/// видно, поэтому оно ждёт своей очереди.
///
/// Тихий момент: главная стоит [settle], а палец не касался экрана [quiet].
/// Не дождались за [limit] или приложение свернули — очередь идёт всё равно.
/// Дальше задачи запускаются по одной с промежутком [gap]. После первого
/// тихого момента и там, где [begin] не звали (фоновые входы, тесты), ожидания
/// нет вовсе.
class LaunchCalm {
  LaunchCalm._();
  static final LaunchCalm instance = LaunchCalm._();

  @visibleForTesting
  factory LaunchCalm.forTest() => LaunchCalm._();

  static const Duration settle = Duration(seconds: 3);
  static const Duration quiet = Duration(milliseconds: 1500);
  static const Duration limit = Duration(seconds: 45);
  static const Duration gap = Duration(milliseconds: 400);

  Completer<void>? _open;
  Stopwatch? _sinceHome, _sinceTouch;
  Timer? _poll, _late;
  AppLifecycleListener? _life;

  /// Хвост очереди: следующая задача ждёт предыдущую и промежуток.
  Future<void> _tail = Future<void>.value();

  bool get waiting => _open != null && !_open!.isCompleted;

  /// Начало запуска, до первого кадра.
  void begin() {
    if (_open != null) return;
    _open = Completer<void>();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _life = AppLifecycleListener(onHide: _release);
    _late = Timer(limit, _release);
  }

  /// Главная на экране.
  void homeShown() {
    if (!waiting || _sinceHome != null) return;
    _sinceHome = clock()..start();
    _poll = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final touch = _sinceTouch;
      if (_sinceHome!.elapsed >= settle && (touch == null || touch.elapsed >= quiet)) _release();
    });
  }

  @visibleForTesting
  Stopwatch Function() clock = Stopwatch.new;

  bool _down = false;

  void _onPointer(PointerEvent e) {
    if (e is PointerHoverEvent) return;
    _down = e is! PointerUpEvent && e is! PointerCancelEvent;
    _sinceTouch = clock()..start();
  }

  /// Короткая передышка: главная видна, палец убран и лента встала. Для
  /// работы в доли секунды, которую ждать до тихого момента нельзя.
  Future<void> pause([Duration rest = const Duration(milliseconds: 280)]) async {
    while (waiting) {
      final touch = _sinceTouch;
      if (_sinceHome != null && !_down && (touch == null || touch.elapsed >= rest)) return;
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  void _release() {
    if (!waiting) return;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    _poll?.cancel();
    _late?.cancel();
    _life?.dispose();
    _open!.complete();
  }

  /// Дождаться своей очереди. [cap] — сколько ждать самое большее: реклама не
  /// должна опаздывать из-за того, кто листает без остановки.
  Future<void> turn({Duration? cap}) async {
    if (!waiting) return;
    final open = _open!.future;
    if (cap != null) {
      await Future.any<void>([open, Future<void>.delayed(cap)]);
      return;
    }
    final before = _tail;
    final mine = Completer<void>();
    _tail = mine.future;
    await open;
    await before;
    Timer(gap, mine.complete);
  }
}
