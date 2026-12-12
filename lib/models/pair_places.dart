import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show Distance, LatLng, LengthUnit;

import 'memory.dart';

/// Места воспоминаний на карте «Где мы» (макет «Б. Всё на одной карте»,
/// https://claude.ai/artifact/AqjFKkUzQ6g6PbSy9h5tg5).

const double _earthRadiusM = 6371008.8;
const Distance _distance = Distance();

/// Ближе этого — одно место в итоге «N мест»: два воспоминания из одной
/// кофейни — одно место.
const double kSamePlaceMeters = 150;

/// Какие воспоминания встают на карту: с координатами, не запечатанные
/// капсулы, секретные — только при открытом замке ленты. Лента на главной
/// замка не знает, поэтому оттуда секретных нет вовсе.
List<Memory> mappableMemories(
  Iterable<Memory> all, {
  bool secretUnlocked = false,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  return [
    for (final m in all)
      if (m.latitude != null &&
          m.longitude != null &&
          !(m.latitude == 0 && m.longitude == 0) &&
          !m.sealedNow(at) &&
          !(m.isSecret && !secretUnlocked))
        m,
  ];
}

/// Сколько метров в одной точке экрана на шаре радиусом [radius] точек (у
/// центра шара).
double globeMetersPerPx(double radius) => _earthRadiusM / radius;

/// Сколько метров в одной точке экрана на плоской карте (веб-Меркатор).
double mapMetersPerPx(double zoom, double lat) =>
    156543.03392 * math.cos(lat * math.pi / 180) / math.pow(2, zoom);

/// Стопка меток: воспоминания, стоящие ближе порога. Новое — первым, его фото
/// на обложке.
class PlaceCluster {
  PlaceCluster(this.memories) : center = _centerOf(memories);

  final List<Memory> memories;
  final LatLng center;

  int get count => memories.length;

  /// Обложка — первое воспоминание с картинкой; null — значок вида.
  Memory get lead => memories.firstWhere((m) => placeCover(m) != null, orElse: () => memories.first);

  /// Самое частое название места в стопке; null — названий нет.
  String? get title {
    final counts = <String, int>{};
    for (final m in memories) {
      final n = m.locationName?.trim() ?? '';
      if (n.isNotEmpty) counts[n] = (counts[n] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  double metersFrom(LatLng p) => _distance.as(LengthUnit.Meter, center, p);

  /// Номер стопки, устойчивый между пересборками: по её самому старому
  /// воспоминанию. Нужен ключам меток, чтобы те не мигали.
  String get key => memories.reduce((a, b) => a.createdAt.isBefore(b.createdAt) ? a : b).id;

  static LatLng _centerOf(List<Memory> ms) {
    var lat = 0.0, lng = 0.0;
    for (final m in ms) {
      lat += m.latitude!;
      lng += m.longitude!;
    }
    return LatLng(lat / ms.length, lng / ms.length);
  }
}

/// Стопки по порогу [meters]. Жадно, от нового к старому: воспоминание
/// встаёт в первую стопку, чей первый элемент ближе порога.
List<PlaceCluster> clusterPlaces(List<Memory> memories, {required double meters}) {
  final sorted = [...memories]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  final groups = <List<Memory>>[];
  final anchors = <LatLng>[];
  for (final m in sorted) {
    final p = LatLng(m.latitude!, m.longitude!);
    var placed = false;
    for (var i = 0; i < groups.length; i++) {
      if (_distance.as(LengthUnit.Meter, anchors[i], p) <= meters) {
        groups[i].add(m);
        placed = true;
        break;
      }
    }
    if (!placed) {
      groups.add([m]);
      anchors.add(p);
    }
  }
  return [for (final g in groups) PlaceCluster(g)];
}

/// Картинка метки: фото, кадр видео, обложка песни, книги, фильма. У «18+»
/// картинки нет — на карте её не размыть касанием, как в ленте.
String? placeCover(Memory m) {
  if (m.isAdult) return null;
  String? ok(String? s) => (s == null || s.trim().isEmpty) ? null : s;
  return ok(m.imageUrl) ??
      ok(m.imageUrls?.isNotEmpty == true ? m.imageUrls!.first : null) ??
      ok(m.musicCoverUrl) ??
      ok(m.bookCoverUrl) ??
      ok(m.moviePosterUrl);
}

/// Итог под картой: «12 мест · 5 стран · с мая 2024».
class PlacesSummary {
  const PlacesSummary({required this.places, required this.countries, required this.since});

  final int places;
  final int countries;
  final DateTime? since;

  static const empty = PlacesSummary(places: 0, countries: 0, since: null);
}

/// [countryOf] — код страны по точке (офлайн-границы), null — не нашлась.
PlacesSummary summarizePlaces(
  List<Memory> memories, {
  required String? Function(double lat, double lng) countryOf,
}) {
  if (memories.isEmpty) return PlacesSummary.empty;
  final places = clusterPlaces(memories, meters: kSamePlaceMeters);
  final countries = <String>{};
  for (final c in places) {
    final code = countryOf(c.center.latitude, c.center.longitude);
    if (code != null) countries.add(code);
  }
  final since = memories.map((m) => m.createdAt).reduce((a, b) => a.isBefore(b) ? a : b);
  return PlacesSummary(places: places.length, countries: countries.length, since: since);
}
