import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../map/map_tiles.dart';

/// Что за место — по нему значок и цвет строки.
enum NearbyKind { ours, cafe, food, bar, park, fun }

class NearbyPlace {
  const NearbyPlace({required this.name, required this.kind, required this.point, required this.meters});
  final String name;
  final NearbyKind kind;
  final LatLng point;
  final double meters;
}

const _distance = Distance();

NearbyKind? _kindOf(Map tags) => switch ((tags['amenity'] ?? tags['leisure'] ?? '').toString()) {
      'cafe' || 'ice_cream' => NearbyKind.cafe,
      'restaurant' || 'fast_food' => NearbyKind.food,
      'bar' || 'pub' => NearbyKind.bar,
      'park' || 'garden' => NearbyKind.park,
      'cinema' || 'theatre' => NearbyKind.fun,
      _ => null,
    };

List<NearbyPlace> _nearestFirstByName(Iterable<NearbyPlace> all) {
  final best = <String, NearbyPlace>{};
  for (final p in all) {
    final k = p.name.toLowerCase();
    final had = best[k];
    if (had == null || p.meters < had.meters) best[k] = p;
  }
  return best.values.toList()..sort((a, b) => a.meters.compareTo(b.meters));
}

/// Ответ Overpass: точки и контуры (у контура — центр) с именем.
List<NearbyPlace> parseOverpassPlaces(dynamic body, {required LatLng from}) {
  final elements = body is Map ? body['elements'] : null;
  if (elements is! List) return const [];
  final out = <NearbyPlace>[];
  for (final e in elements) {
    if (e is! Map) continue;
    final tags = e['tags'];
    if (tags is! Map) continue;
    final name = (tags['name'] ?? '').toString().trim();
    final kind = _kindOf(tags);
    final c = e['center'] is Map ? e['center'] as Map : e;
    final lat = (c['lat'] as num?)?.toDouble(), lng = (c['lon'] as num?)?.toDouble();
    if (name.isEmpty || kind == null || lat == null || lng == null) continue;
    final p = LatLng(lat, lng);
    out.add(NearbyPlace(name: name, kind: kind, point: p, meters: _distance.as(LengthUnit.Meter, from, p)));
  }
  return _nearestFirstByName(out);
}

/// Место воспоминания пары: имя и точка.
typedef MemoryPlace = ({String name, double lat, double lng});

/// Места пары из воспоминаний в пределах 30 км — «наши места».
List<NearbyPlace> memoryPlaces(List<MemoryPlace> places, {required LatLng from}) => _nearestFirstByName([
      for (final m in places)
        if (m.name.trim().isNotEmpty)
          NearbyPlace(
            name: m.name.trim(),
            kind: NearbyKind.ours,
            point: LatLng(m.lat, m.lng),
            meters: _distance.as(LengthUnit.Meter, from, LatLng(m.lat, m.lng)),
          ),
    ]).where((p) => p.meters <= 30000).toList();

/// Строки «Рядом»: до двух наших мест, дальше заведения, всего шесть.
List<NearbyPlace> mergeNearby(List<NearbyPlace> ours, List<NearbyPlace> osm, {int max = 6}) {
  final list = [...ours.take(2)];
  final taken = {for (final p in list) p.name.toLowerCase()};
  for (final p in osm) {
    if (list.length >= max) break;
    if (taken.add(p.name.toLowerCase())) list.add(p);
  }
  return list;
}

/// «120 м», «2,1 км». Ближе 10 м — 10: точнее телефон всё равно не знает.
String distanceLabel(double meters, String lang) {
  final comma = lang != 'en' && lang != 'zh';
  final km = lang == 'fr' ? 'km' : (lang == 'ru' || lang == 'uk' ? 'км' : 'km');
  final m = lang == 'ru' || lang == 'uk' ? 'м' : 'm';
  if (meters < 1000) return '${((meters / 10).round() * 10).clamp(10, 990)} $m';
  final v = (meters / 1000).toStringAsFixed(1);
  return '${comma ? v.replaceAll('.', ',') : v} $km';
}

/// Заведения вокруг точки — Overpass API (данные OpenStreetMap, без ключа).
Future<List<NearbyPlace>> fetchNearby(LatLng at, {http.Client? client}) async {
  final c = client ?? http.Client();
  final q = '[out:json][timeout:10];('
      'node(around:600,${at.latitude},${at.longitude})[amenity~"^(cafe|restaurant|bar|pub|cinema|theatre|ice_cream)\$"][name];'
      'way(around:800,${at.latitude},${at.longitude})[leisure~"^(park|garden)\$"][name];'
      ');out center 40;';
  try {
    final r = await c
        .post(Uri.parse('https://overpass-api.de/api/interpreter'),
            headers: MapTiles.headers, body: {'data': q})
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) return const [];
    return parseOverpassPlaces(jsonDecode(utf8.decode(r.bodyBytes)), from: at);
  } catch (e) {
    debugPrint('fetchNearby: $e');
    return const [];
  } finally {
    if (client == null) c.close();
  }
}
