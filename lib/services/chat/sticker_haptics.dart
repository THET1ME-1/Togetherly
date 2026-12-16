import 'dart:math' as math;

import 'package:flutter/services.dart';

/// Вибрация стикеров Ту (16.12.2026): дорожка из `sticker.json` → волна с
/// силой для своего канала (`FxHaptics.kt`, `FxHapticsPlayer` в
/// `AppDelegate.swift`).
///
/// Перенос `haptics.js` мастерской: те же виды и импульсы, только в
/// браузере силы нет и мягкость там делалась длиной импульса, а здесь у
/// каждого импульса своя сила. Событие — `[t, вид, сила 0…1, длительность,
/// доп.]`, t и длительность в секундах.
///
/// Виды: tick, tap, knock, thud, heart, swell, rise, fall, purr, rumble,
/// crackle, patter, flutter — что каждый значит, написано в `haptics.js`.
class HapticPulse {
  const HapticPulse(this.at, this.len, this.amp);

  /// Начало и длина в мс от начала эффекта, сила 0…1.
  final int at;
  final int len;
  final double amp;
}

/// Импульсы одного события, от его начала.
List<HapticPulse> hapticPulsesOf(List<dynamic> ev, double Function() rnd) {
  final kind = ev.length > 1 ? ev[1].toString() : '';
  final k = ev.length > 2 && ev[2] is num ? (ev[2] as num).toDouble() : 0.5;
  final d = ev.length > 3 && ev[3] is num ? (ev[3] as num).toDouble() : 0.0;
  final extra = ev.length > 4 ? ev[4] : null;
  final ms = math.max(0.0, d * 1000);
  final out = <HapticPulse>[];
  void add(double at, double len, double amp) =>
      out.add(HapticPulse(at.round(), math.max(4, len.round()), amp.clamp(0.0, 1.0)));
  // Волна: ровные ступени по 13 мс с силой по огибающей.
  void env(double Function(double u) f) {
    for (var x = 0.0; x < ms; x += 13) {
      final a = f(x / ms);
      if (a > 0.04) add(x, 13, a);
    }
  }

  switch (kind) {
    case 'tick':
      add(0, 6, 0.3 + 0.45 * k);
    case 'tap':
      add(0, 12, 0.35 + 0.45 * k);
    case 'knock':
      add(0, 22, 0.5 + 0.5 * k);
    case 'thud':
      add(0, 40 + 16 * k, 0.65 + 0.35 * k);
      add(40 + 16 * k + 45, 10, 0.25 + 0.3 * k);
    case 'heart':
      final gap = ((extra is num ? extra.toDouble() : 0.15)) * 1000;
      add(0, 16, 0.45 + 0.45 * k);
      add(gap, 12, 0.3 + 0.35 * k);
    case 'swell':
      env((u) => k * 0.85 * math.sin(math.pi * u));
    case 'rise':
      env((u) => k * 0.85 * math.pow(u, 1.5).toDouble());
    case 'fall':
      env((u) => k * 0.85 * math.pow(1 - u, 1.5).toDouble());
    case 'purr':
      for (var x = 0.0; x < ms; x += 28 + 8 * rnd()) {
        add(x, 7, 0.18 + 0.3 * k);
      }
    case 'rumble':
      for (var x = 0.0; x < ms;) {
        final u = x / ms;
        final e = extra == 'up' ? 0.35 + 0.65 * u : 1.0;
        final period = 16 + 10 * rnd();
        add(x, period - 4, (0.3 + 0.6 * k) * e);
        x += period;
      }
    case 'crackle':
      for (var x = 0.0; x < ms;) {
        final u = x / ms;
        add(x, 6, (0.35 + 0.5 * k) * (1 - 0.5 * u));
        x += 14 + 56 * u + 20 * rnd();
      }
    case 'patter':
      final mean = 1000 / (extra is num ? extra.toDouble() : 14);
      for (var x = 0.0; x < ms;) {
        add(x, 6, 0.25 + 0.4 * k);
        x += mean * (0.4 + 1.2 * rnd()) * (1 + x / ms);
      }
    case 'flutter':
      final period = 1000 / (extra is num ? extra.toDouble() : 8);
      var i = 0;
      for (var x = 0.0; x < ms; x += period, i++) {
        add(x, 6, (0.2 + 0.3 * k) * (0.7 + 0.3 * math.sin(i * 1.3)));
      }
  }
  return out;
}

/// Волна для канала: отрезки (мс) и сила 0…255. На стыках импульсов
/// берётся больший; паузы короче 5 мс мотор не заметит — склеиваются.
({List<int> timings, List<int> amps}) stickerWaveform(List<dynamic> events, double len) {
  final n = (len * 1000).ceil() + 200;
  final amp = List<int>.filled(n, 0);
  for (var i = 0; i < events.length; i++) {
    final ev = events[i];
    if (ev is! List || ev.isEmpty || ev[0] is! num) continue;
    // Тот же разброс, что у браузера: семя от номера события.
    var s = 9001 + i * 7919;
    double rnd() => (s = (s * 16807) % 2147483647) / 2147483647;
    final t0 = ((ev[0] as num) * 1000).round();
    for (final p in hapticPulsesOf(ev, rnd)) {
      final a = (p.amp * 255).round().clamp(1, 255);
      for (var x = t0 + p.at; x < math.min(n, t0 + p.at + p.len); x++) {
        if (x >= 0 && a > amp[x]) amp[x] = a;
      }
    }
  }
  final timings = <int>[];
  final amps = <int>[];
  var x = 0;
  while (x < n) {
    var y = x;
    while (y < n && amp[y] == amp[x]) {
      y++;
    }
    final a = amp[x];
    if (a == 0 && y - x < 5 && timings.isNotEmpty && y < n) {
      // Короткая пауза — продолжение прошлого отрезка.
      timings[timings.length - 1] += y - x;
    } else {
      timings.add(y - x);
      amps.add(a);
    }
    x = y;
  }
  // Хвост тишины не нужен.
  while (amps.isNotEmpty && amps.last == 0) {
    amps.removeLast();
    timings.removeLast();
  }
  return (timings: timings, amps: amps);
}

/// Играет дорожку стикера. Молчит, если вибрации нет или канал не ответил.
abstract final class StickerHaptics {
  static const _channel = MethodChannel('love_app/fx_haptics');

  static Future<void> play(List<dynamic>? events, double len) async {
    if (events == null || events.isEmpty) return;
    final w = stickerWaveform(events, len);
    if (w.timings.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>('play', {'timings': w.timings, 'amps': w.amps});
    } catch (_) {
      // Нет канала (тест, старое устройство) — без вибрации.
    }
  }

  static Future<void> stop() async {
    try {
      await _channel.invokeMethod<bool>('stop');
    } catch (_) {}
  }
}
