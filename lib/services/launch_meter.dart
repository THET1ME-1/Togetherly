import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fortune_service.dart';

/// Как прошли первые двадцать секунд на настоящем телефоне.
///
/// Рывки входа с ноутбука видно плохо: у эмулятора свой диск и своя
/// видеокарта. Сводка уходит туда же, куда замер страницы гадания
/// (`journalctl -u hotpath | grep гадание-замер`), не чаще раза в день и только
/// у тех, кому гадание открыто. Внутри одни числа.
class LaunchMeter {
  LaunchMeter._();

  static const Duration window = Duration(seconds: 20);
  static const String _dayKey = 'launch_meter_day';

  static final LaunchSummary _sum = LaunchSummary();
  static bool _on = false;

  static void begin() {
    if (_on) return;
    _on = true;
    SchedulerBinding.instance.addTimingsCallback(_add);
    Timer(window, () => SchedulerBinding.instance.removeTimingsCallback(_add));
  }

  static void _add(List<FrameTiming> frames) {
    for (final f in frames) {
      _sum.add(
        at: f.timestampInMicroseconds(FramePhase.vsyncStart) ~/ 1000,
        ui: (f.vsyncOverhead + f.buildDuration).inMicroseconds / 1000,
        raster: f.rasterDuration.inMicroseconds / 1000,
      );
    }
  }

  /// Отправить, когда окно закроется: пару главная к тому времени уже знает.
  static Future<void> report(String Function() group) async {
    if (!_on) return;
    await Future<void>.delayed(window);
    try {
      final groupId = group();
      if (groupId.isEmpty) return;
      final f = FortuneService.instance;
      if (!FortuneService.isOpen(await f.cached(groupId))) return;
      final p = await SharedPreferences.getInstance();
      final now = DateTime.now(), day = '${now.year}-${now.month}-${now.day}';
      if (p.getString(_dayKey) == day) return;
      final info = await PackageInfo.fromPlatform();
      final sent = await f.api(groupId, {
        'op': 'log',
        'd': {
          'вход': _sum.toJson(),
          'сборка': info.buildNumber,
          'гц': PlatformDispatcher.instance.views.first.display.refreshRate.round(),
        },
      });
      // Закрыли приложение раньше, чем ушло, — попробует следующий вход.
      if (sent['ok'] == true) await p.setString(_dayKey, day);
    } catch (_) {}
  }
}

/// Сводка кадров: сколько длиннее 34 мс, кто держал и когда.
class LaunchSummary {
  int _frames = 0, _ui = 0, _raster = 0, _long = 0;
  double _worst = 0;
  int? _from;

  /// Сколько мс потеряно в каждые две секунды.
  final List<int> _lost = [];

  void add({required int at, required double ui, required double raster}) {
    final slot = (at - (_from ??= at)) ~/ 2000;
    if (slot < 0 || slot > 9) return;
    _frames++;
    final len = math.max(ui, raster);
    if (len > _worst) _worst = len;
    if (len <= 34) return;
    _long++;
    if (ui > 34) _ui++;
    if (raster > 34) _raster++;
    while (_lost.length <= slot) {
      _lost.add(0);
    }
    _lost[slot] += len.round();
  }

  Map<String, dynamic> toJson() =>
      {'кадров': _frames, 'длинных': _long, 'поток': _ui, 'растр': _raster, 'худший': _worst.round(), 'потеряно': _lost};
}
