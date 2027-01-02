import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show Distance, LatLng, LengthUnit;
import 'package:pocketbase/pocketbase.dart';

/// Наша точка (TOG-7, 12.12.2026): место, которое пара отметила сама — дом,
/// работа, учёба. Один приходит — второму «Аня пришла: Дом», если он это
/// включил. Сервер считает приход по точке показа места
/// (`pocketbase/hotpath/place_arrivals.py`), здесь — запись и «кто сейчас тут».
class PairPoint {
  const PairPoint({
    required this.id,
    required this.groupId,
    required this.authorUid,
    required this.name,
    required this.icon,
    required this.lat,
    required this.lng,
    this.radius = 200,
    this.pinScale = 1,
    this.who = 'both',
    this.arrive = true,
    this.leave = false,
  });

  final String id;
  final String groupId;
  final String authorUid;
  final String name;

  /// Имя значка Material Symbols (`home`, `work`…).
  final String icon;
  final double lat;
  final double lng;

  /// Зона, м: от [kPointRadiusMin] до [kPointRadiusMax].
  final double radius;

  /// Во сколько раз булавка на карте больше обычной, общая для пары.
  final double pinScale;

  /// Чей приход считать: `both` или uid одного из пары.
  final String who;

  /// Сообщать второму о приходе и об уходе.
  final bool arrive;
  final bool leave;

  LatLng get at => LatLng(lat, lng);

  /// Точка внутри зоны.
  bool contains(LatLng p) => const Distance().as(LengthUnit.Meter, at, p) <= radius;

  static double _num(Object? v, double or) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? or);

  factory PairPoint.fromPb(RecordModel r) {
    final d = r.data;
    final icon = '${d['icon'] ?? ''}'.trim();
    final radius = _num(d['radius'], 0);
    // Точки до этого поля несут 0 или пусто — обычный размер.
    final pin = _num(d['pin_scale'], 0);
    return PairPoint(
      id: r.id,
      groupId: '${d['group_id'] ?? ''}',
      authorUid: '${d['author_uid'] ?? ''}',
      name: '${d['name'] ?? ''}'.trim(),
      icon: icon.isEmpty ? 'location_on' : icon,
      lat: _num(d['lat'], 0),
      lng: _num(d['lng'], 0),
      radius: radius > 0 ? radius : 200,
      pinScale: pin > 0 ? pin.clamp(kPointPinMin, kPointPinMax) : 1,
      who: '${d['who'] ?? ''}'.isEmpty ? 'both' : '${d['who']}',
      arrive: d['notify_arrive'] != false,
      leave: d['notify_leave'] == true,
    );
  }

  Map<String, dynamic> toMap({required String groupId}) => {
        'id': id,
        'group_id': groupId,
        'author_uid': authorUid,
        'name': name,
        'icon': icon,
        'lat': lat,
        'lng': lng,
        'radius': radius,
        'pin_scale': pinScale,
        'who': who,
        'notify_arrive': arrive,
        'notify_leave': leave,
      };

  PairPoint copyWith({
    String? name,
    String? icon,
    double? lat,
    double? lng,
    double? radius,
    double? pinScale,
    String? who,
    bool? arrive,
    bool? leave,
  }) =>
      PairPoint(
        id: id,
        groupId: groupId,
        authorUid: authorUid,
        name: name ?? this.name,
        icon: icon ?? this.icon,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        radius: radius ?? this.radius,
        pinScale: pinScale ?? this.pinScale,
        who: who ?? this.who,
        arrive: arrive ?? this.arrive,
        leave: leave ?? this.leave,
      );
}

/// Готовое название точки: значок и ключ строки.
class PointPreset {
  const PointPreset(this.icon, this.key, this.glyph);
  final String icon;
  final String key;
  final IconData glyph;
}

const List<PointPreset> kPointPresets = [
  PointPreset('home', 'wp.ptHome', Icons.home_rounded),
  PointPreset('work', 'wp.ptWork', Icons.work_rounded),
  PointPreset('school', 'wp.ptStudy', Icons.school_rounded),
  PointPreset('fitness_center', 'wp.ptGym', Icons.fitness_center_rounded),
];

/// Пределы зоны, м — те же, что держит сервер (`place_arrivals.py`).
const double kPointRadiusMin = 50;
const double kPointRadiusMax = 1000;

/// Пределы размера булавки и шаг ползунка.
const double kPointPinMin = .6;
const double kPointPinMax = 1.8;
const double kPointPinStep = .1;

/// Зона ровным числом: до 200 м через 10, до 500 через 25, дальше через 50.
double pointRadiusSnap(double meters) {
  final m = meters.clamp(kPointRadiusMin, kPointRadiusMax);
  final step = m < 200 ? 10 : (m < 500 ? 25 : 50);
  return ((m / step).round() * step).toDouble();
}

/// Ползунок зоны 0…1: равный сдвиг меняет зону в одинаковое число раз,
/// поэтому маленькие зоны выбираются так же точно, как большие.
double pointRadiusToSlider(double meters) =>
    math.log(meters.clamp(kPointRadiusMin, kPointRadiusMax) / kPointRadiusMin) /
    math.log(kPointRadiusMax / kPointRadiusMin);

double pointRadiusFromSlider(double t) =>
    kPointRadiusMin * math.pow(kPointRadiusMax / kPointRadiusMin, t.clamp(0.0, 1.0));

/// Значок точки по имени: готовые — свои, остальное — булавка.
IconData pointGlyph(String icon) {
  for (final p in kPointPresets) {
    if (p.icon == icon) return p.glyph;
  }
  return Icons.location_on_rounded;
}
