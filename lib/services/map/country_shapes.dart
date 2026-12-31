import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Path, PathFillType, Rect, Offset, Size;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;

import '../../models/globe_math.dart';
import '../../widgets/map/country_layer.dart' show CountryLayer;
import '../../widgets/map/land_shapes.dart' show LandRing;
import 'globe_mesh.dart';

/// Страны Natural Earth 50m, на телефоне: счёт «12 мест · 4 страны» и
/// закраска стран на «Совместной карте». Точки пары наружу не уходят.
/// Файл пишет `tool/gen_map_assets.py --countries`.
///
/// Код — ISO alpha-3. `---` — ничья земля: Крым в исходных данных записан за
/// Россией, а у приложения люди по обе стороны, поэтому его не красим ни с
/// кем и страной не считаем (27.12.2026).
class CountryShapes {
  CountryShapes._(this.all) : byCode = {for (final c in all) if (!c.neutral) c.code: c};

  final List<CountryShape> all;
  final Map<String, CountryShape> byCode;

  static Future<CountryShapes>? _loaded;

  /// Один раз на запуск: разбор — миллисекунды.
  static Future<CountryShapes> load() =>
      _loaded ??= rootBundle.load('assets/map/countries.bin').then((d) => parse(d).._prepare());

  /// Нарезка для планеты. Пока её нет, шар рисуется контурами, как раньше.
  (GlobeMesh, GlobeMesh)? mesh;

  void _prepare() => GlobeMesh.build([for (final c in all) c.rings])
      .then<void>((m) => mesh = m)
      .catchError((Object e) => debugPrint('GlobeMesh: $e'));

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
    final out = <CountryShape>[];
    for (var c = 0; c < count; c++) {
      final code = String.fromCharCodes([data.getUint8(o), data.getUint8(o + 1), data.getUint8(o + 2)]);
      o += 3;
      final west = f32(), south = f32(), east = f32(), north = f32();
      final pinLng = f32(), pinLat = f32(), size = f32();
      final rings = <Float32List>[];
      for (var r = u32(); r > 0; r--) {
        final n = u32();
        final pts = Float32List(n * 2);
        for (var i = 0; i < n * 2; i++) {
          pts[i] = f32();
        }
        rings.add(_unwrapped(pts));
      }
      // Чукотка и Фиджи лежат по обе стороны линии смены дат: рамка — по
      // выправленным долготам, они уходят за ±180.
      var w = west, e = east;
      for (final r in rings) {
        for (var i = 0; i < r.length; i += 2) {
          w = math.min(w, r[i]);
          e = math.max(e, r[i]);
        }
      }
      out.add(CountryShape(code, w, south, e, north, pinLat, pinLng, size, rings));
    }
    return CountryShapes._(out);
  }

  /// Кольцо с соседними точками +180 и -180 — та же линия, но проверка «внутри
  /// ли» увидела бы в ней полосу через весь мир: долготы выправляем подряд.
  static Float32List _unwrapped(Float32List r) {
    var last = r[0];
    for (var i = 2; i < r.length; i += 2) {
      while (r[i] - last > 180) {
        r[i] -= 360;
      }
      while (r[i] - last < -180) {
        r[i] += 360;
      }
      last = r[i];
    }
    return r;
  }

  /// Дальше этого от границы — точка ничья (море). Берега упрощены, и точка
  /// на набережной без запаса вышла бы «в море».
  static const double nearKm = 40;

  /// Код страны (`MDA`, `FRA`) или null.
  String? countryOf(double lat, double lng) => shapeAt(lat, lng)?.code;

  CountryShape? shapeAt(double lat, double lng, {double near = nearKm}) {
    for (final c in all) {
      if (c.contains(lng, lat)) return c.neutral ? null : c;
    }
    // Рядом с берегом — ближайшая по краю, если не дальше [near].
    final kx = math.cos(lat * math.pi / 180);
    CountryShape? best;
    var bestKm = near;
    final pad = near / 111.0;
    for (final c in all) {
      if (lng < c.west - pad / math.max(kx, .1) || lng > c.east + pad / math.max(kx, .1)) continue;
      if (lat < c.south - pad || lat > c.north + pad) continue;
      final d = c.edgeKm(lng, lat, kx);
      if (d < bestKm) {
        bestKm = d;
        best = c;
      }
    }
    return best == null || best.neutral ? null : best;
  }
}

class CountryShape {
  CountryShape(this.code, this.west, this.south, this.east, this.north, this.pinLat, this.pinLng, this.size, this.rings);

  final String code;
  final double west, south, east, north;

  /// Самое просторное место внутри контура — туда встаёт сердечко.
  final double pinLat, pinLng;

  /// Сторона квадрата той же площади, градусы.
  final double size;

  final List<Float32List> rings;

  bool get neutral => code == '---';

  late final Vec3 pin = Vec3.fromLatLng(pinLat, pinLng);

  /// Кольца точками на сфере — для шара.
  late final List<LandRing> onSphere = [
    for (final r in rings)
      LandRing([for (var i = 0; i < r.length; i += 2) Vec3.fromLatLng(r[i + 1], r[i])]),
  ];

  /// Те же кольца с точками не чаще 0,12° — для шара на весь экран: ближе
  /// друг к другу они всё равно сливаются, а кадр поворота дешевле.
  late final List<LandRing> onSphereFar = [
    for (final r in onSphere)
      if (_thin(r.points) case final p when p.length >= 4) LandRing(p) else r,
  ];

  static List<Vec3> _thin(List<Vec3> pts) {
    final step = math.cos(.12 * math.pi / 180);
    final out = [pts.first];
    for (final p in pts) {
      if (out.last.dot(p) < step) out.add(p);
    }
    return out;
  }

  /// Чётно-нечётное правило по всем кольцам: дыры вычитаются сами.
  bool contains(double x, double y) =>
      _inside(x, y) || (west < -180 && _inside(x - 360, y)) || (east > 180 && _inside(x + 360, y));

  bool _inside(double x, double y) {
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

  /// Силуэт для карточек: длинная сторона — 100, без кусков на другом краю
  /// света (Гвиана у Франции, Аляска у США остались бы, и страны не узнать).
  late final ({Path path, Size size}) silhouette = _silhouette();
  Offset _pinAt = Offset.zero;

  /// Место сердечка на силуэте.
  Offset get pinInSilhouette {
    silhouette;
    return _pinAt;
  }

  ({Path path, Size size}) _silhouette() {
    double area(Float32List r) {
      var a = 0.0;
      final n = r.length ~/ 2;
      for (var i = 0, j = n - 1; i < n; j = i++) {
        a += r[j * 2] * r[i * 2 + 1] - r[i * 2] * r[j * 2 + 1];
      }
      return a.abs();
    }

    Offset mid(Float32List r) {
      var x = 0.0, y = 0.0;
      final n = r.length ~/ 2;
      for (var i = 0; i < n; i++) {
        x += r[i * 2];
        y += r[i * 2 + 1];
      }
      return Offset(x / n, y / n);
    }

    // Фиджи и Чукотка лежат по обе стороны линии смены дат: долготы кольца
    // выправляем подряд, чтобы силуэт не растянулся через весь мир.
    Float32List unwrap(Float32List r, double near) {
      final out = Float32List.fromList(r);
      var last = near;
      for (var i = 0; i < out.length; i += 2) {
        while (out[i] - last > 180) {
          out[i] -= 360;
        }
        while (out[i] - last < -180) {
          out[i] += 360;
        }
        last = out[i];
      }
      return out;
    }

    final big = rings.reduce((a, b) => area(unwrap(a, a[0])) >= area(unwrap(b, b[0])) ? a : b);
    final main = unwrap(big, big[0]);
    final c = mid(main);
    final k = math.max(.2, math.cos(c.dy * math.pi / 180));
    final keep = [
      main,
      for (final r in rings)
        if (!identical(r, big))
          if (unwrap(r, c.dx) case final u when Offset((mid(u).dx - c.dx) * k, mid(u).dy - c.dy).distance < size * 1.5) u,
    ];
    var box = Rect.fromLTRB(double.infinity, double.infinity, -double.infinity, -double.infinity);
    for (final r in keep) {
      for (var i = 0; i < r.length; i += 2) {
        final x = r[i] * k, y = -r[i + 1];
        box = Rect.fromLTRB(math.min(box.left, x), math.min(box.top, y), math.max(box.right, x), math.max(box.bottom, y));
      }
    }
    final s = 100 / math.max(box.width, box.height);
    Offset at(double lng, double lat) => Offset((lng * k - box.left) * s, (-lat - box.top) * s);
    _pinAt = at(pinLng, pinLat);
    final path = Path()..fillType = PathFillType.evenOdd;
    for (final r in keep) {
      CountryLayer.addSoftRing(path, [for (var i = 0; i < r.length; i += 2) at(r[i], r[i + 1])], 1.3);
    }
    return (path: path, size: Size(box.width * s, box.height * s));
  }
}
