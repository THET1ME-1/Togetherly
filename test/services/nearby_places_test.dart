import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:love_app/services/chat/nearby_places.dart';

/// «Рядом» на экране места (экран 7 макета): места пары из воспоминаний и
/// заведения из OpenStreetMap. Ответ Overpass снят в центре Кишинёва.
void main() {
  const here = LatLng(47.0245, 28.8323);
  dynamic fixture() => jsonDecode(File('test/fixtures/overpass_nearby.json').readAsStringSync());

  test('Overpass: ближе — выше, одно имя — одной строкой, вид по тегу', () {
    final list = parseOverpassPlaces(fixture(), from: here);
    expect(list.first.name, 'Pizza Mania');
    expect(list.first.meters, inInclusiveRange(170, 200));
    expect(list.first.kind, NearbyKind.food);
    expect(list.where((p) => p.name == 'Pizza Mania').length, 1);
    for (var i = 1; i < list.length; i++) {
      expect(list[i].meters >= list[i - 1].meters, isTrue);
    }
    expect(list.firstWhere((p) => p.name == 'Naringi').kind, NearbyKind.cafe);
    expect(list.firstWhere((p) => p.name == 'Piana Vyshnia').kind, NearbyKind.bar);
  });

  test('парк — по центру контура', () {
    final list = parseOverpassPlaces({
      'elements': [
        {'type': 'way', 'center': {'lat': 47.0255, 'lon': 28.8323}, 'tags': {'name': 'Парк', 'leisure': 'park'}},
      ],
    }, from: here);
    expect(list.single.kind, NearbyKind.park);
    expect(list.single.meters, inInclusiveRange(100, 120));
  });

  test('мусор — пусто, без имени — пропуск', () {
    expect(parseOverpassPlaces('x', from: here), isEmpty);
    expect(parseOverpassPlaces({'elements': [{'type': 'node', 'lat': 1, 'lon': 1, 'tags': {}}]}, from: here), isEmpty);
  });

  test('места воспоминаний — первыми, дальше заведения, всего не больше шести', () {
    final mem = memoryPlaces([
      (name: 'Наше место', lat: 47.03, lng: 28.84),
      (name: 'Наше место', lat: 47.03, lng: 28.84),
      (name: '', lat: 47.0, lng: 28.8),
      (name: 'Далеко', lat: 48.5, lng: 28.8),
    ], from: here);
    expect(mem.map((p) => p.name), ['Наше место']);
    expect(mem.single.kind, NearbyKind.ours);
    final all = mergeNearby(mem, parseOverpassPlaces(fixture(), from: here));
    expect(all.length, 6);
    expect(all.first.kind, NearbyKind.ours);
  });

  test('расстояние подписью', () {
    expect(distanceLabel(120, 'ru'), '120 м');
    expect(distanceLabel(2140, 'ru'), '2,1 км');
    expect(distanceLabel(2140, 'en'), '2.1 km');
    expect(distanceLabel(12, 'ru'), '10 м');
  });
}
