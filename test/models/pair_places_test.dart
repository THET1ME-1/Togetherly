import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:love_app/models/memory.dart';
import 'package:love_app/models/pair_places.dart';

/// Места воспоминаний на карте «Где мы»: что попадает на карту, как метки
/// собираются в стопки и что пишется в итоге.
void main() {
  Memory m(String id, double? lat, double? lng,
          {DateTime? at,
          bool secret = false,
          bool adult = false,
          bool sealed = false,
          DateTime? openAt,
          String? image,
          String? place,
          MemoryType type = MemoryType.photo}) =>
      Memory(
        id: id,
        groupId: 'g',
        authorUid: 'a',
        authorName: 'А',
        type: type,
        createdAt: at ?? DateTime(2025, 5, 1),
        latitude: lat,
        longitude: lng,
        isSecret: secret,
        isAdult: adult,
        sealed: sealed,
        openAt: openAt,
        imageUrl: image,
        locationName: place,
      );

  group('что идёт на карту', () {
    final now = DateTime(2026, 12, 12);

    test('без координат и с нулями — нет', () {
      final out = mappableMemories([m('1', null, null), m('2', 0, 0), m('3', 47.0, 28.8)], now: now);
      expect(out.map((e) => e.id), ['3']);
    });

    test('секретное — только при открытом замке', () {
      final all = [m('1', 47, 28, secret: true), m('2', 47, 28)];
      expect(mappableMemories(all, now: now).map((e) => e.id), ['2']);
      expect(mappableMemories(all, now: now, secretUnlocked: true).length, 2);
    });

    test('запечатанная капсула — нет, раскрытая — да', () {
      final all = [
        m('1', 47, 28, sealed: true, openAt: DateTime(2027, 1, 1)),
        m('2', 47, 28, sealed: true, openAt: DateTime(2026, 1, 1)),
      ];
      expect(mappableMemories(all, now: now).map((e) => e.id), ['2']);
    });
  });

  group('стопки', () {
    test('ближе порога — одна стопка, новое сверху', () {
      final a = m('a', 47.0105, 28.8638, at: DateTime(2024, 5, 14));
      final b = m('b', 47.0110, 28.8640, at: DateTime(2025, 1, 2));
      final c = m('c', 48.8566, 2.3522);
      final cl = clusterPlaces([a, b, c], meters: 1000);
      expect(cl.length, 2);
      final home = cl.firstWhere((e) => e.count == 2);
      expect(home.memories.first.id, 'b');
      expect(home.center.latitude, closeTo(47.01, 0.01));
    });

    test('дальше порога — разные стопки', () {
      final cl = clusterPlaces([m('a', 47.0, 28.8), m('b', 47.1, 28.8)], meters: 1000);
      expect(cl.length, 2);
    });

    test('порог из пикселей: шар радиусом 300 точек, 44 точки — около 934 км', () {
      expect(globeMetersPerPx(300) * 44, closeTo(934000, 3000));
    });

    test('порог из пикселей: карта, зум 15 на широте 47 — около 3,26 м на точку', () {
      expect(mapMetersPerPx(15, 47), closeTo(3.26, 0.05));
    });
  });

  group('итоги и обложка', () {
    test('места — точки дальше 150 м; с какого времени — самое раннее', () {
      final all = [
        m('a', 47.0105, 28.8638, at: DateTime(2024, 5, 14)),
        m('b', 47.0106, 28.8639, at: DateTime(2025, 1, 2)),
        m('c', 48.8566, 2.3522, at: DateTime(2025, 3, 1)),
      ];
      final s = summarizePlaces(all, countryOf: (lat, lng) => lat > 48 ? 'FR' : 'MD');
      expect(s.places, 2);
      expect(s.countries, 2);
      expect(s.since, DateTime(2024, 5, 14));
    });

    test('обложка — фото, у «18+» — нет', () {
      expect(placeCover(m('a', 1, 1, image: 'x.jpg')), 'x.jpg');
      expect(placeCover(m('a', 1, 1, image: 'x.jpg', adult: true)), isNull);
    });

    test('название стопки — самое частое место', () {
      final cl = clusterPlaces([
        m('a', 47.0105, 28.8638, place: 'Кофейня'),
        m('b', 47.0106, 28.8639, place: 'Парк'),
        m('c', 47.0107, 28.8637, place: 'Кофейня'),
      ], meters: 1000);
      expect(cl.single.title, 'Кофейня');
    });

    test('расстояние до места', () {
      final c = clusterPlaces([m('a', 48.8566, 2.3522)], meters: 1).single;
      expect(c.metersFrom(const LatLng(47.0105, 28.8638)), closeTo(1981000, 5000));
    });
  });
}
