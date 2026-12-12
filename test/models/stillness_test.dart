import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/stillness.dart';

/// Режим покоя геопозиции: 10 минут на одном месте — геопозиция спит,
/// сдвинулся — просыпается.
void main() {
  const lat = 47.0105, lng = 28.8638;
  const min = 60000;

  test('10 минут на месте — пора спать, 9 — ещё нет', () {
    final t = StillnessTracker();
    t.onFix(lat, lng, 10, 0);
    t.onFix(lat + .0002, lng, 10, 5 * min); // ~22 м — дрожание, не движение
    expect(t.shouldSleep(9 * min), isFalse);
    expect(t.shouldSleep(10 * min), isTrue);
    expect(t.sinceMs, 0);
  });

  test('ушёл дальше 100 м — отсчёт заново с новой точки', () {
    final t = StillnessTracker();
    t.onFix(lat, lng, 10, 0);
    final moved = t.onFix(lat + .002, lng, 10, 8 * min); // ~220 м
    expect(moved, isTrue);
    expect(t.shouldSleep(12 * min), isFalse);
    expect(t.shouldSleep(18 * min), isTrue);
    expect(t.sinceMs, 8 * min);
  });

  test('неточная точка движением не считается', () {
    final t = StillnessTracker();
    t.onFix(lat, lng, 10, 0);
    expect(t.onFix(lat + .002, lng, 400, 3 * min), isFalse);
    expect(t.shouldSleep(10 * min), isTrue);
  });

  test('без единой точки спать нельзя', () {
    expect(StillnessTracker().shouldSleep(60 * min), isFalse);
  });

  test('с поправкой на точность: 120 м при точности 40 — ещё на месте', () {
    final t = StillnessTracker();
    t.onFix(lat, lng, 40, 0);
    // ~111 м: дальше 100, но в пределах 100 + точность.
    expect(t.onFix(lat + .001, lng, 40, min), isFalse);
  });

  test('reset — новый отсчёт с первой точки после пробуждения', () {
    final t = StillnessTracker();
    t.onFix(lat, lng, 10, 0);
    t.reset();
    expect(t.shouldSleep(30 * min), isFalse);
    t.onFix(lat, lng, 10, 30 * min);
    expect(t.shouldSleep(40 * min), isTrue);
  });
}
