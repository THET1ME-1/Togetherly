import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:love_app/models/pair_point.dart';
import 'package:pocketbase/pocketbase.dart';

/// Наши точки (TOG-7): то, что пара отмечает сама, и кто сейчас в точке.
void main() {
  RecordModel rec(Map<String, dynamic> data) => RecordModel.fromJson({'id': 'p1', ...data});

  test('из записи и обратно', () {
    final p = PairPoint.fromPb(rec({
      'group_id': 'g', 'author_uid': 'a', 'name': 'Дом', 'icon': 'home',
      'lat': 47.01, 'lng': 28.86, 'radius': 200, 'who': 'both',
      'notify_arrive': true, 'notify_leave': false,
    }));
    expect(p.name, 'Дом');
    expect(p.radius, 200);
    expect(p.arrive, isTrue);
    expect(p.leave, isFalse);
    final m = p.toMap(groupId: 'g');
    expect(m['notify_arrive'], true);
    expect(m['who'], 'both');
    expect(m['group_id'], 'g');
  });

  test('пустые поля — разумные значения: зона 200, приход вкл., уход выкл.', () {
    final p = PairPoint.fromPb(rec({'name': 'Х', 'lat': 1, 'lng': 2}));
    expect(p.radius, 200);
    expect(p.who, 'both');
    expect(p.arrive, isTrue);
    expect(p.leave, isFalse);
    expect(p.icon, 'location_on');
  });

  test('кто в точке: внутри зоны — да, за зоной — нет', () {
    final p = PairPoint.fromPb(rec({'name': 'Дом', 'lat': 47.0105, 'lng': 28.8638, 'radius': 100}));
    expect(p.contains(const LatLng(47.0106, 28.8639)), isTrue);
    expect(p.contains(const LatLng(47.0125, 28.8638)), isFalse); // ~220 м
  });

  test('размер значка: туда и обратно, у прежних точек обычный, за пределы не выходит', () {
    PairPoint of(Object? v) => PairPoint.fromPb(rec({'name': 'Дом', 'lat': 1, 'lng': 2, 'pin_scale': v}));
    expect(of(1.4).pinScale, 1.4);
    expect(of(1.4).toMap(groupId: 'g')['pin_scale'], 1.4);
    expect(of(null).pinScale, 1);
    expect(of(0).pinScale, 1);
    expect(of(50).pinScale, kPointPinMax);
  });

  test('зона: ровные числа, ползунок обратим, прежние размеры не сбиваются', () {
    for (final m in [50.0, 100.0, 200.0, 400.0, 1000.0]) {
      expect(pointRadiusSnap(m), m);
      expect(pointRadiusFromSlider(pointRadiusToSlider(m)), closeTo(m, 1e-6));
    }
    expect(pointRadiusSnap(123), 120);
    expect(pointRadiusSnap(333), 325);
    expect(pointRadiusSnap(5), 50);
    expect(pointRadiusSnap(5000), 1000);
  });

  test('готовые названия — дом, работа, учёба, спортзал', () {
    expect(kPointPresets.map((e) => e.icon), ['home', 'work', 'school', 'fitness_center']);
  });
}
