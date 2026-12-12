import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

/// Границы стран Natural Earth 110m (`assets/map/countries_110m.bin`, пишет
/// `tool/gen_map_assets.py`). Нужны одному: сосчитать «N стран» у мест
/// воспоминаний на самом телефоне — точки пары не уходят ни в какой
/// геокодер.
class CountryShapes {
  CountryShapes._(this._countries);

  final List<_Country> _countries;

  static Future<CountryShapes>? _loaded;

  /// Один раз на запуск: 90 КБ разбираются за миллисекунды.
  static Future<CountryShapes> load() => _loaded ??=
      rootBundle.load('assets/map/countries_110m.bin').then(parse);

  static CountryShapes parse(ByteData data) {
    var o = 0;
    int u32() {
      final v = data.getUint32(o, Endian.little);
      o += 4;
      return v;
    }

    double f32() {
      final v = data.getFloat32(o, Endian.little);
      o += 4;
      return v;
    }

    final count = u32();
    final out = <_Country>[];
    for (var c = 0; c < count; c++) {
      final code = String.fromCharCodes([data.getUint8(o), data.getUint8(o + 1), data.getUint8(o + 2)]).trim();
      o += 3;
      final west = f32(), south = f32(), east = f32(), north = f32();
      final rings = <Float32List>[];
      for (var r = u32(); r > 0; r--) {
        final n = u32();
        final pts = Float32List(n * 2);
        for (var i = 0; i < n * 2; i++) {
          pts[i] = f32();
        }
        rings.add(pts);
      }
      out.add(_Country(code, west, south, east, north, rings));
    }
    return CountryShapes._(out);
  }

  /// Дальше этого от границы — точка ничья (море). 110m режет берега, и
  /// Одесса или Крит без запаса вышли бы «в море».
  static const double nearKm = 40;

  /// Код страны (ADM0_A3: `MDA`, `FRA`) или null.
  String? countryOf(double lat, double lng) {
    for (final c in _countries) {
      if (c.contains(lng, lat)) return c.code;
    }
    // Рядом с берегом — ближайшая по краю, если не дальше [nearKm].
    final kx = math.cos(lat * math.pi / 180);
    String? best;
    var bestKm = nearKm;
    final pad = nearKm / 111.0;
    for (final c in _countries) {
      if (lng < c.west - pad / math.max(kx, .1) || lng > c.east + pad / math.max(kx, .1)) continue;
      if (lat < c.south - pad || lat > c.north + pad) continue;
      final d = c.edgeKm(lng, lat, kx);
      if (d < bestKm) {
        bestKm = d;
        best = c.code;
      }
    }
    return best;
  }
}

class _Country {
  _Country(this.code, this.west, this.south, this.east, this.north, this.rings);

  final String code;
  final double west, south, east, north;
  final List<Float32List> rings;

  /// Чётно-нечётное правило по всем кольцам: дыры вычитаются сами.
  bool contains(double x, double y) {
    if (x < west || x > east || y < south || y > north) return false;
    var inside = false;
    for (final r in rings) {
      final n = r.length ~/ 2;
      for (var i = 0, j = n - 1; i < n; j = i++) {
        final xi = r[i * 2], yi = r[i * 2 + 1], xj = r[j * 2], yj = r[j * 2 + 1];
        if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) inside = !inside;
      }
    }
    return inside;
  }

  /// Расстояние до ближайшего края, км (плоское приближение — хватает на
  /// десятки километров).
  double edgeKm(double x, double y, double kx) {
    var best = double.infinity;
    for (final r in rings) {
      final n = r.length ~/ 2;
      for (var i = 0, j = n - 1; i < n; j = i++) {
        final ax = r[j * 2] * kx, ay = r[j * 2 + 1], bx = r[i * 2] * kx, by = r[i * 2 + 1];
        final px = x * kx, py = y;
        final dx = bx - ax, dy = by - ay;
        final l2 = dx * dx + dy * dy;
        final t = l2 == 0 ? 0.0 : (((px - ax) * dx + (py - ay) * dy) / l2).clamp(0.0, 1.0);
        final ex = ax + t * dx - px, ey = ay + t * dy - py;
        final d = math.sqrt(ex * ex + ey * ey) * 111.2;
        if (d < best) best = d;
      }
    }
    return best;
  }
}
