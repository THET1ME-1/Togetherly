import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show Distance, LatLng, LengthUnit;

/// Режим покоя геопозиции (12.12.2026, владелец: «местоположение не
/// считается, пока человек долго в одном месте, типа квартиры, и только когда
/// начал идти в другое место, карта заработает»).
///
/// Решает одно: пора ли усыплять геопозицию. Человек «на месте», пока его
/// точки не уходят от опорной дальше [radius] (плюс точность самой точки, не
/// больше [radius]): у дома GPS гуляет на десятки метров, и без поправки
/// дрожание будило бы карту. Покой — [still] без движения.
class StillnessTracker {
  StillnessTracker({this.radius = 100, this.still = const Duration(minutes: 10), this.maxAccuracy = 100});

  /// Дальше этого от опорной точки — движение, м.
  final double radius;

  /// Сколько стоять на месте до сна.
  final Duration still;

  /// Точка хуже этой точности движением не считается (вышка вместо спутника
  /// даёт скачки на сотни метров).
  final double maxAccuracy;

  LatLng? _anchor;
  int? _since;

  /// С какого момента человек на месте (мс); null — точек ещё не было.
  int? get sinceMs => _since;

  /// Опорная точка — где человек стоит.
  LatLng? get anchor => _anchor;

  /// Новая точка. true — человек сдвинулся (отсчёт пошёл заново).
  bool onFix(double lat, double lng, double accuracy, int nowMs) {
    final p = LatLng(lat, lng);
    final a = _anchor;
    if (a == null) {
      _anchor = p;
      _since = nowMs;
      return false;
    }
    if (!accuracy.isFinite || accuracy > maxAccuracy) return false;
    final d = const Distance().as(LengthUnit.Meter, a, p);
    if (d <= radius + math.min(accuracy, radius)) return false;
    _anchor = p;
    _since = nowMs;
    return true;
  }

  /// Пора спать: стоит на месте не меньше [still].
  bool shouldSleep(int nowMs) {
    final s = _since;
    return s != null && nowMs - s >= still.inMilliseconds;
  }

  /// Проснулись — отсчёт с первой новой точки.
  void reset() {
    _anchor = null;
    _since = null;
  }
}
