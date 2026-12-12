import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart' show Position;

import '../../models/live_location_tuning.dart';

/// Событие своей службы геопозиции Android: точка или «пошёл» от датчика
/// движения.
sealed class PairLocationEvent {
  const PairLocationEvent();
}

class PairLocationFix extends PairLocationEvent {
  const PairLocationFix(this.position, {required this.sleeping});
  final Position position;

  /// Точка страховочного запроса сна (редкая, сетевая).
  final bool sleeping;
}

class PairLocationMotion extends PairLocationEvent {
  const PairLocationMotion();
}

/// Своя служба показа места на Android (`location/PairLocationService.kt`,
/// режим покоя 12.12.2026): ведёт точку, спит и просыпается от датчика
/// движения. Каналы — `love_app/pair_location` и `…/events`.
class PairLocationAndroid {
  PairLocationAndroid._();
  static final PairLocationAndroid instance = PairLocationAndroid._();

  static const MethodChannel _ch = MethodChannel('love_app/pair_location');
  static const EventChannel _ev = EventChannel('love_app/pair_location/events');

  /// План для службы из профиля Dart.
  @visibleForTesting
  static Map<String, Object> planOf(LiveLocationTuning t) => {
        'high': t.highAccuracy,
        'intervalMs': t.interval.inMilliseconds,
        'distance': t.distanceFilter,
        'wakeLock': t.wakeLock,
      };

  /// Разбор события службы.
  @visibleForTesting
  static PairLocationEvent? parse(Object? raw) {
    if (raw is! Map) return null;
    if (raw['t'] == 'motion') return const PairLocationMotion();
    if (raw['t'] != 'fix') return null;
    double n(String k, [double or = 0]) => (raw[k] as num?)?.toDouble() ?? or;
    final time = (raw['time'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
    return PairLocationFix(
      Position(
        latitude: n('lat'),
        longitude: n('lng'),
        timestamp: DateTime.fromMillisecondsSinceEpoch(time),
        accuracy: n('acc'),
        altitude: n('alt'),
        altitudeAccuracy: 0,
        heading: n('heading', -1),
        headingAccuracy: 0,
        speed: n('speed'),
        speedAccuracy: 0,
      ),
      sleeping: raw['sleeping'] == true,
    );
  }

  Stream<PairLocationEvent>? _events;

  /// Точки и пробуждения службы.
  Stream<PairLocationEvent> get events =>
      _events ??= _ev.receiveBroadcastStream().map(parse).where((e) => e != null).cast<PairLocationEvent>();

  /// Поднять службу (только на переднем плане — Android 12+) и вести точку.
  Future<bool> start({required String title, required String text, required LiveLocationTuning tune}) =>
      _call('start', {'title': title, 'text': text, 'plan': planOf(tune)});

  /// Вести точку по новому профилю — без перезапуска уведомления.
  Future<bool> track(LiveLocationTuning tune) => _call('track', {'plan': planOf(tune)});

  /// Покой: спутник и замок процессора сняты, будит датчик движения.
  Future<bool> sleep() => _call('sleep');

  Future<bool> stop() => _call('stop');

  Future<bool> _call(String method, [Map<String, Object>? args]) async {
    try {
      return await _ch.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false;
    } catch (e) {
      debugPrint('PairLocationAndroid.$method: $e');
      return false;
    }
  }
}

/// Пробуждение показа места на iPhone (`LocationWake` в `AppDelegate.swift`):
/// система следит за выходом из круга и крупными сдвигами. Только с «Всегда».
class LocationWakeIos {
  LocationWakeIos._();
  static final LocationWakeIos instance = LocationWakeIos._();

  static const MethodChannel _ch = MethodChannel('love_app/location_always');
  static const EventChannel _ev = EventChannel('love_app/location_wake');

  Stream<String>? _events;

  /// «exit» — вышел из круга, «moved» — крупный сдвиг.
  Stream<String> get events => _events ??= _ev.receiveBroadcastStream().map((e) => '$e');

  Future<bool> canWake() => _bool('canWake');

  Future<bool> arm(double lat, double lng, {double radius = 150}) =>
      _bool('armWake', {'lat': lat, 'lng': lng, 'radius': radius});

  Future<void> disarm() => _bool('disarmWake');

  Future<bool> _bool(String method, [Map<String, Object>? args]) async {
    try {
      return await _ch.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false;
    } catch (e) {
      debugPrint('LocationWakeIos.$method: $e');
      return false;
    }
  }
}
