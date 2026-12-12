import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/live_location_tuning.dart';
import 'package:love_app/services/live_location_service.dart';
import 'package:love_app/services/location/pair_location_bridge.dart';

/// Мост своей службы показа места Android (режим покоя): план — те же числа,
/// что в профиле Dart; события службы разбираются в точку или «пошёл».
void main() {
  test('план службы — числа профиля фона', () {
    final plan = PairLocationAndroid.planOf(liveLocationTuning(foreground: false, android: true));
    expect(plan, {'high': true, 'intervalMs': 60000, 'distance': 40, 'wakeLock': true});
  });

  test('точка службы', () {
    final e = PairLocationAndroid.parse({
      't': 'fix', 'lat': 47.01, 'lng': 28.86, 'acc': 12.0, 'heading': -1.0, 'speed': 0.0,
      'alt': 80.0, 'time': 1787000000000, 'sleeping': true,
    });
    expect(e, isA<PairLocationFix>());
    final f = e! as PairLocationFix;
    expect(f.position.latitude, 47.01);
    expect(f.position.accuracy, 12);
    expect(f.sleeping, isTrue);
  });

  test('«пошёл» от датчика движения', () {
    expect(PairLocationAndroid.parse({'t': 'motion'}), isA<PairLocationMotion>());
  });

  test('мусор — мимо', () {
    expect(PairLocationAndroid.parse('x'), isNull);
    expect(PairLocationAndroid.parse({'t': 'что-то'}), isNull);
  });

  test('точка покоя у партнёра: still + since', () {
    final p = LivePoint.fromMap({'lat': 1, 'lng': 2, 'accuracy': 5, 'updatedAt': 100, 'still': true, 'since': 50});
    expect(p.stillSince, 50);
    expect(LivePoint.fromMap({'lat': 1, 'lng': 2, 'updatedAt': 100, 'since': 50}).stillSince, 0);
  });
}
