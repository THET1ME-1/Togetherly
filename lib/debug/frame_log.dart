import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'perf_ablate.dart';

/// Журнал долгих кадров в logcat для замеров запуска. Живёт только в сборке
/// с `--dart-define=PERF_ABLATE=true`, в обычной вырезается компилятором.
///
/// Строка: `КАДР <мс от main> сборка=<мс> растр=<мс> ожидание=<мс>`.
/// `ожидание` — от сигнала экрана до начала сборки: столько главный поток был
/// занят другим.
class FrameLog {
  FrameLog._();

  static final Stopwatch _clock = Stopwatch();

  static void start() {
    if (!PerfAblate.enabled) return;
    _clock.start();
    if (PerfAblate.off('names')) {
      debugProfileBuildsEnabledUserWidgets = true;
      debugProfileLayoutsEnabled = true;
    }
    final base = PlatformDispatcher.instance;
    int? zero;
    WidgetsBinding.instance.addTimingsCallback((frames) {
      for (final f in frames) {
        final at = f.timestampInMicroseconds(FramePhase.vsyncStart);
        zero ??= at - _clock.elapsedMicroseconds;
        final b = f.buildDuration.inMicroseconds / 1000, r = f.rasterDuration.inMicroseconds / 1000, w = f.vsyncOverhead.inMicroseconds / 1000;
        if (b + w < 17 && r < 17) continue;
        // ignore: avoid_print
        print('КАДР ${((at - zero!) / 1000).round()} сборка=${b.toStringAsFixed(1)} растр=${r.toStringAsFixed(1)} ожидание=${w.toStringAsFixed(1)}');
      }
    });
    // ignore: avoid_print
    print('КАДР старт экран=${base.views.first.display.refreshRate}');
  }

  /// Метка этапа в том же журнале.
  static void mark(String what) {
    if (!PerfAblate.enabled) return;
    // ignore: avoid_print
    print('КАДР-МЕТКА ${_clock.elapsedMilliseconds} $what');
  }
}
