import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Canvas, BlendMode, Color, Offset, Paint, Rect, VertexMode, Vertices;

import 'package:dart_earcut/dart_earcut.dart';

import '../../models/globe_math.dart';

/// Страны, заранее нарезанные на треугольники прямо на сфере.
///
/// Раньше каждый кадр поворота строил контуры всех стран заново и отдавал их
/// видеокарте кривыми: заливка и две обводки, тридцать три тысячи точек
/// (владелец 31.12.2026: «карта лагает на виде планеты, 30 фпс»). Здесь
/// нарезка одна на запуск, а кадр — поворот точек да готовые треугольники.
class GlobeMesh {
  GlobeMesh._(
    this._xyz,
    this._tri,
    this._cells,
    this._cellOf,
    this._line,
    this._bits,
    this._bitOf,
    this._caps,
    this._cellCaps,
    this._bitCaps,
  );

  /// Точки сферы подряд: x, y, z. Клетка — кусок страны 5 на 5 градусов со
  /// своими точками и треугольниками: за край экрана ушла она одна, а не вся
  /// Россия.
  final Float32List _xyz;

  /// Начало клетки: первая точка, первый номер треугольника; последняя — конец.
  final Int32List _cells;

  /// Первая клетка страны.
  final Int32List _cellOf;

  /// Номера точек внутри своей клетки.
  final Uint8List _tri;

  /// Граница кусками по [_bit] отрезков: начало, конец, продолжает ли прошлый.
  final Float32List _line;
  final Int32List _bits, _bitOf;

  /// Шапки стран, клеток и кусков границы: центр и угловой радиус.
  final Float32List _caps, _cellCaps, _bitCaps;

  int get points => _xyz.length ~/ 3;
  int get triangles => _tri.length ~/ 3;

  static const int _bit = 24;

  /// Клетка нарезки: треугольник не длиннее неё, иначе плоская грань на
  /// выпуклом шаре вылезла бы за берег.
  static const double _cell = 5;

  /// Ближе этого точки границы сливаются (градусы): для крупного шара и для
  /// целого, где страна мельче.
  static const double _near = .2, _nearFar = .45;

  /// До этого радиуса хватает грубой нарезки.
  static const double farRadius = 330;

  /// Крупнее этого радиуса контур уже рисуют подробно, путями.
  static const double maxRadius = 1500;

  /// Подробная и грубая нарезки.
  static Future<(GlobeMesh, GlobeMesh)> build(List<List<Float32List>> countries) =>
      Isolate.run(() => (cut(countries), cut(countries, far: true)));

  static GlobeMesh cut(List<List<Float32List>> countries, {bool far = false}) {
    final near = far ? _nearFar : _near;
    final xyz = <double>[], line = <double>[], caps = <double>[], cellCaps = <double>[], bitCaps = <double>[];
    final tri = <int>[], cells = <int>[], cellOf = <int>[0], bits = <int>[], bitOf = <int>[0];
    for (final country in countries) {
      final rings = [for (final r in country) _smooth(_poled(_thin(r, near)), near)];
      final base = xyz.length ~/ 3;
      for (final (outer, holes) in _grouped(rings)) {
        _cut(outer, holes, (poly, holeAt) {
          final ids = Earcut.triangulateRaw(poly, holeIndices: holeAt);
          // Номер точки — байт: клетка пестрее (шхеры) делится на части.
          var seen = <int, int>{};
          void open() {
            seen = {};
            cells.addAll([xyz.length ~/ 3, tri.length]);
          }

          open();
          int vertex(int i) => seen[i] ??= () {
            _push(xyz, poly[i * 2], poly[i * 2 + 1]);
            return seen.length;
          }();
          for (var i = 0; i + 2 < ids.length; i += 3) {
            if (seen.length > 250) {
              _cap(cellCaps, xyz, cells[cells.length - 2]);
              open();
            }
            tri.addAll([vertex(ids[i]), vertex(ids[i + 1]), vertex(ids[i + 2])]);
          }
          if (xyz.length ~/ 3 == cells[cells.length - 2]) {
            cells.length -= 2;
          } else {
            _cap(cellCaps, xyz, cells[cells.length - 2]);
          }
        });
      }
      cellOf.add(cells.length ~/ 2);
      _cap(caps, xyz, base);

      for (final r in rings) {
        final n = r.length ~/ 2;
        var from = line.length ~/ 3, follows = 0;
        void close({required bool goes}) {
          final to = line.length ~/ 3;
          if (to - from > 1) {
            bits.addAll([from, to, follows]);
            _cap(bitCaps, line, from);
          }
          from = to;
          follows = goes && to > 0 ? 1 : 0;
        }

        for (var i = 0; i <= n; i++) {
          final j = i % n, k = (i + 1) % n;
          _push(line, r[j * 2], r[j * 2 + 1]);
          // Линию смены дат и полюс берегом не обводим: это край карты, не суши.
          final seam = (r[j * 2].abs() == 180 && r[k * 2] == r[j * 2]) || r[j * 2 + 1] < -89.5 || r[k * 2 + 1] < -89.5;
          if (seam) {
            close(goes: false);
          } else if (line.length ~/ 3 - from > _bit && i < n) {
            close(goes: true);
            // Стык общий: следующий кусок начинается той же точкой.
            _push(line, r[j * 2], r[j * 2 + 1]);
          }
        }
        close(goes: false);
      }
      bitOf.add(bits.length ~/ 3);
    }
    cells.addAll([xyz.length ~/ 3, tri.length]);
    return GlobeMesh._(
      Float32List.fromList(xyz),
      Uint8List.fromList(tri),
      Int32List.fromList(cells),
      Int32List.fromList(cellOf),
      Float32List.fromList(line),
      Int32List.fromList(bits),
      Int32List.fromList(bitOf),
      Float32List.fromList(caps),
      Float32List.fromList(cellCaps),
      Float32List.fromList(bitCaps),
    );
  }

  static void _push(List<double> out, double lng, double lat) {
    final v = Vec3.fromLatLng(lat, lng);
    out
      ..add(v.x)
      ..add(v.y)
      ..add(v.z);
  }

  static void _cap(List<double> caps, List<double> xyz, int from) {
    var x = 0.0, y = 0.0, z = 0.0;
    for (var i = from * 3; i < xyz.length; i += 3) {
      x += xyz[i];
      y += xyz[i + 1];
      z += xyz[i + 2];
    }
    final l = math.max(1e-9, math.sqrt(x * x + y * y + z * z));
    var low = 1.0;
    for (var i = from * 3; i < xyz.length; i += 3) {
      low = math.min(low, (xyz[i] * x + xyz[i + 1] * y + xyz[i + 2] * z) / l);
    }
    caps.addAll([x / l, y / l, z / l, math.acos(low.clamp(-1.0, 1.0))]);
  }

  static List<double> _thin(Float32List r, double near) {
    final out = <double>[r[0], r[1]];
    for (var i = 2; i < r.length; i += 2) {
      final dy = r[i + 1] - out[out.length - 1];
      final dx = (r[i] - out[out.length - 2]) * (r[i + 1].abs() > 85 ? 1 : math.cos(r[i + 1] * math.pi / 180));
      if (dx * dx + dy * dy >= near * near) out.addAll([r[i], r[i + 1]]);
    }
    if (out.length > 2 && (out[0] - out[out.length - 2]).abs() + (out[1] - out[out.length - 1]).abs() < 1e-6) {
      out.length -= 2;
    }
    return out.length >= 8 ? out : [for (final v in r) v];
  }

  /// Кольцо вокруг полюса (Антарктида) долготами не замкнуто: дотягиваем до
  /// самого полюса, иначе в середине остаётся дыра.
  static List<double> _poled(List<double> r) {
    final w = r[0], e = r[r.length - 2];
    return (e - w).abs() < 300 ? r : [...r, e, -90, w, -90];
  }

  /// Срезаем углы: упрощённые границы иначе торчат зубцами. У соседей точки
  /// общие, поэтому и срез у обоих одинаковый. Не дальше шага от угла: на
  /// длинной прямой границе между тремя странами иначе осталась бы щель.
  static List<double> _smooth(List<double> r, double near) {
    final n = r.length ~/ 2;
    final out = <double>[];
    bool edge(int i) => r[i * 2].abs() == 180 || r[i * 2 + 1] < -89.5;
    for (var i = 0; i < n; i++) {
      final a = (i + n - 1) % n, b = (i + 1) % n;
      if (edge(i)) {
        out.addAll([r[i * 2], r[i * 2 + 1]]);
        continue;
      }
      for (final j in [a, b]) {
        final dx = r[j * 2] - r[i * 2], dy = r[j * 2 + 1] - r[i * 2 + 1];
        final t = math.min(.25, near * .4 / math.max(1e-9, math.sqrt(dx * dx + dy * dy)));
        out.addAll([r[i * 2] + dx * t, r[i * 2 + 1] + dy * t]);
      }
    }
    return out;
  }

  /// Кольцо внутри кольца — дыра (Лесото в ЮАР).
  static List<(List<double>, List<List<double>>)> _grouped(List<List<double>> rings) {
    bool inside(double x, double y, List<double> r) {
      var hit = false;
      final n = r.length ~/ 2;
      for (var i = 0, j = n - 1; i < n; j = i++) {
        if ((r[i * 2 + 1] > y) != (r[j * 2 + 1] > y) &&
            x < (r[j * 2] - r[i * 2]) * (y - r[i * 2 + 1]) / (r[j * 2 + 1] - r[i * 2 + 1]) + r[i * 2]) {
          hit = !hit;
        }
      }
      return hit;
    }

    final outer = <(List<double>, List<List<double>>)>[], holes = <List<double>>[];
    for (final r in rings) {
      final depth = rings.where((o) => !identical(o, r) && inside(r[0], r[1], o)).length;
      if (depth.isOdd) {
        holes.add(r);
      } else {
        outer.add((r, []));
      }
    }
    for (final h in holes) {
      for (final o in outer) {
        if (inside(h[0], h[1], o.$1)) {
          o.$2.add(h);
          break;
        }
      }
    }
    return outer;
  }

  static void _cut(
    List<double> outer,
    List<List<double>> holes,
    void Function(List<double> poly, List<int>? holeAt) use,
  ) {
    var w = double.infinity, s = double.infinity, e = -double.infinity, n = -double.infinity;
    for (var i = 0; i < outer.length; i += 2) {
      w = math.min(w, outer[i]);
      e = math.max(e, outer[i]);
      s = math.min(s, outer[i + 1]);
      n = math.max(n, outer[i + 1]);
    }
    for (var x = (w / _cell).floor() * _cell; x < e; x += _cell) {
      final strip = _half(_half(outer, 0, x, true), 0, x + _cell, false);
      if (strip.length < 6) continue;
      final stripHoles = [for (final h in holes) _half(_half(h, 0, x, true), 0, x + _cell, false)];
      for (var y = (s / _cell).floor() * _cell; y < n; y += _cell) {
        final poly = _half(_half(strip, 1, y, true), 1, y + _cell, false);
        if (poly.length < 6) continue;
        final at = <int>[];
        for (final h in stripHoles) {
          if (h.length < 6) continue;
          final p = _half(_half(h, 1, y, true), 1, y + _cell, false);
          if (p.length < 6) continue;
          at.add(poly.length ~/ 2);
          poly.addAll(p);
        }
        use(poly, at.isEmpty ? null : at);
      }
    }
  }

  /// Часть кольца по одну сторону прямой.
  static List<double> _half(List<double> r, int axis, double at, bool above) {
    final out = <double>[];
    final n = r.length ~/ 2;
    double side(int i) => above ? r[i * 2 + axis] - at : at - r[i * 2 + axis];
    for (var i = 0; i < n; i++) {
      final j = (i + 1) % n;
      final a = side(i), b = side(j);
      if (a >= 0) out.addAll([r[i * 2], r[i * 2 + 1]]);
      if ((a > 0 && b < 0) || (a < 0 && b > 0)) {
        final t = a / (a - b);
        final p = [r[i * 2] + (r[j * 2] - r[i * 2]) * t, r[i * 2 + 1] + (r[j * 2 + 1] - r[i * 2 + 1]) * t];
        p[axis] = at;
        out.addAll(p);
      }
    }
    return out;
  }
}

/// Кадр: где страны на экране при этом повороте. Живёт один `paint`.
class GlobeMeshFrame {
  GlobeMeshFrame(this.mesh, this.basis, this.radius, this.center, this.screen);

  final GlobeMesh mesh;
  final GlobeBasis basis;
  final double radius;
  final Offset center;
  final Rect screen;

  bool sees(int country) => _inView(mesh._caps, country * 4);

  /// Шапка хоть краем на видимой стороне и на экране.
  bool _inView(Float32List caps, int at) {
    final x = caps[at], y = caps[at + 1], z = caps[at + 2], size = caps[at + 3];
    final b = basis;
    if (size < math.pi / 2 && x * b.c.x + y * b.c.y + z * b.c.z < -math.sin(size)) return false;
    final px = center.dx + radius * (x * b.e.x + y * b.e.y + z * b.e.z);
    final py = center.dy - radius * (x * b.n.x + y * b.n.y + z * b.n.z);
    final far = radius * math.min(size, 2) + 4;
    return px + far > screen.left && px - far < screen.right && py + far > screen.top && py - far < screen.bottom;
  }

  static const int _limit = 65000;

  // Черновики на всё приложение: кадр не заводит новых списков.
  static final Float32List _pos = Float32List(_limit * 2);
  static final Int32List _col = Int32List(_limit);
  static final Uint16List _idx = Uint16List(_limit * 6);
  static final Uint8List _front = Uint8List(256);
  static Float32List _px = Float32List(4096);
  static final List<int> _runs = [];

  Vertices? _ready;
  int _readyOf = -1;

  /// Кадр записан: готовые треугольники страны больше не нужны.
  void dispose() {
    _ready?.dispose();
    _ready = null;
    _readyOf = -1;
  }

  /// Заливка: одна страна или вся видимая суша. Толщина закрашенной страны —
  /// та же заливка пять-шесть раз подряд, поэтому треугольники последней
  /// страны держим.
  void fill(Canvas canvas, Paint paint, {int? only}) {
    if (only != null && _readyOf == only) {
      if (_ready case final v?) canvas.drawVertices(v, BlendMode.srcOver, paint);
      return;
    }
    dispose();
    _readyOf = only ?? -1;
    // Всё, что нужно циклу, — в местных переменных: кадр поворота считает
    // десятки тысяч точек, и обращение мимо них стоило половину его времени.
    final m = mesh, b = basis, src = m._xyz, tri = m._tri, cells = m._cells;
    final pos = _pos, idx = _idx, seen = _front;
    final cx = b.c.x, cy = b.c.y, cz = b.c.z, ex = b.e.x, ey = b.e.y, ez = b.e.z, nx = b.n.x, ny = b.n.y, nz = b.n.z;
    final dx = center.dx, dy = center.dy, r = radius;
    final last = m._cellOf[only == null ? m._cellOf.length - 1 : only + 1];
    var v = 0, k = 0;
    for (var c = only == null ? 0 : m._cellOf[only]; c < last; c++) {
      if (!_inView(m._cellCaps, c * 4)) continue;
      final from = cells[c * 2], n = cells[c * 2 + 2] - from, t0 = cells[c * 2 + 1], t1 = cells[c * 2 + 3];
      if (v + n > _limit || k + t1 - t0 > idx.length) {
        if (k > 0) _draw(canvas, v, k, paint);
        v = 0;
        k = 0;
      }
      var front = 0;
      var s = from * 3, o = v * 2;
      for (var i = 0; i < n; i++) {
        final x = src[s], y = src[s + 1], z = src[s + 2];
        s += 3;
        var u = x * ex + y * ey + z * ez, w = x * nx + y * ny + z * nz;
        if (x * cx + y * cy + z * cz >= 0) {
          seen[i] = 1;
          front++;
        } else {
          // За краем шара — прижимаем к краю, страна обрежется по нему сама.
          seen[i] = 0;
          final l = math.sqrt(u * u + w * w);
          if (l > 1e-9) {
            u /= l;
            w /= l;
          }
        }
        pos[o] = dx + r * u;
        pos[o + 1] = dy - r * w;
        o += 2;
      }
      if (front == 0) continue;
      final whole = front == n;
      for (var i = t0; i < t1; i += 3) {
        final p = tri[i], q = tri[i + 1], t = tri[i + 2];
        if (!whole && seen[p] + seen[q] + seen[t] == 0) continue;
        idx[k] = v + p;
        idx[k + 1] = v + q;
        idx[k + 2] = v + t;
        k += 3;
      }
      v += n;
    }
    if (k > 0) {
      final made = _draw(canvas, v, k, paint, keep: only != null);
      if (only != null) _ready = made;
    }
  }

  static Vertices _draw(Canvas canvas, int v, int k, Paint paint, {bool tinted = false, bool keep = false}) {
    final verts = Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(_pos, 0, v * 2),
      indices: Uint16List.sublistView(_idx, 0, k),
      colors: tinted ? Int32List.sublistView(_col, 0, v) : null,
    );
    canvas.drawVertices(verts, tinted ? BlendMode.dst : BlendMode.srcOver, paint);
    if (!keep) verts.dispose();
    return verts;
  }

  /// Точки границ на экране: общие для всех обводок этого кадра.
  void _trace(int? only) {
    final m = mesh, b = basis, src = m._line, bits = m._bits, runs = _runs;
    final cx = b.c.x, cy = b.c.y, cz = b.c.z, ex = b.e.x, ey = b.e.y, ez = b.e.z, nx = b.n.x, ny = b.n.y, nz = b.n.z;
    final dx = center.dx, dy = center.dy, r = radius;
    final last = m._bitOf[only == null ? m._bitOf.length - 1 : only + 1];
    runs.clear();
    var px = _px;
    var n = 0, start = 0;
    var open = false;
    var lx = 0.0, ly = 0.0;
    for (var c = only == null ? 0 : m._bitOf[only]; c < last; c++) {
      final shown = _inView(m._bitCaps, c * 4);
      if (!shown || !open || bits[c * 3 + 2] == 0) {
        if (n - start > 1) {
          runs
            ..add(start)
            ..add(n);
        } else {
          n = start;
        }
        start = n;
      }
      open = shown;
      if (!shown) continue;
      final from = bits[c * 3], to = bits[c * 3 + 1];
      if (px.length < (n + to - from) * 2) {
        px = _px = Float32List((n + to - from) * 4)..setRange(0, n * 2, px);
      }
      var s = from * 3;
      for (var i = from; i < to; i++) {
        final x = src[s], y = src[s + 1], z = src[s + 2];
        s += 3;
        if (x * cx + y * cy + z * cz < 0) {
          if (n - start > 1) {
            runs
              ..add(start)
              ..add(n);
          } else {
            n = start;
          }
          start = n;
          continue;
        }
        final u = dx + r * (x * ex + y * ey + z * ez), w = dy - r * (x * nx + y * ny + z * nz);
        if (n > start) {
          // Ближе двух точек друг к другу на экране не различить.
          final gx = u - lx, gy = w - ly;
          if (i == from || (i < to - 1 && gx * gx + gy * gy < 4)) continue;
        }
        px[n * 2] = lx = u;
        px[n * 2 + 1] = ly = w;
        n++;
      }
    }
    if (n - start > 1) {
      runs
        ..add(start)
        ..add(n);
    }
  }

  /// Обводка лентой. [soft] — с размытым краем, сглаживание даёт сама лента;
  /// без него дешевле вдвое, годится под цвет заливки.
  void stroke(Canvas canvas, List<({double width, Color color, bool soft})> passes, {int? only}) {
    _trace(only);
    final px = _px, pos = _pos, col = _col, idx = _idx, runs = _runs;
    for (final pass in passes) {
      const blur = .4;
      final full = pass.color.toARGB32(), none = full & 0x00FFFFFF, soft = pass.soft;
      final a = soft ? math.max(0.0, pass.width / 2 - blur / 2) : pass.width / 2, b = pass.width / 2 + blur / 2;
      final paint = Paint()..color = pass.color;
      final row = soft ? 4 : 2, bands = row - 1;
      var v = 0, k = 0;
      for (var g = 0; g < runs.length; g += 2) {
        final from = runs[g], to = runs[g + 1];
        for (var i = from; i < to; i++) {
          if (v + 8 > _limit) {
            // Прошлая точка тянулась к этой, а её в пачке нет: кусок между
            // ними уходит в новую пачку целиком.
            if (i > from) k -= bands * 6;
            if (k > 0) _draw(canvas, v, k, paint, tinted: soft);
            v = 0;
            k = 0;
            if (i > from) i--;
          }
          final p = i > from ? i - 1 : i, q = i < to - 1 ? i + 1 : i;
          final dx = px[q * 2] - px[p * 2], dy = px[q * 2 + 1] - px[p * 2 + 1];
          final l = math.sqrt(dx * dx + dy * dy);
          final ux = l > 1e-6 ? -dy / l : 0.0, uy = l > 1e-6 ? dx / l : 0.0;
          final x = px[i * 2], y = px[i * 2 + 1];
          final o = v * 2;
          if (soft) {
            pos[o] = x - ux * b;
            pos[o + 1] = y - uy * b;
            pos[o + 2] = x - ux * a;
            pos[o + 3] = y - uy * a;
            pos[o + 4] = x + ux * a;
            pos[o + 5] = y + uy * a;
            pos[o + 6] = x + ux * b;
            pos[o + 7] = y + uy * b;
            col[v] = none;
            col[v + 1] = full;
            col[v + 2] = full;
            col[v + 3] = none;
          } else {
            pos[o] = x - ux * a;
            pos[o + 1] = y - uy * a;
            pos[o + 2] = x + ux * a;
            pos[o + 3] = y + uy * a;
          }
          if (i < to - 1) {
            for (var s = v; s < v + bands; s++) {
              idx[k] = s;
              idx[k + 1] = s + 1;
              idx[k + 2] = s + row;
              idx[k + 3] = s + 1;
              idx[k + 4] = s + row + 1;
              idx[k + 5] = s + row;
              k += 6;
            }
          }
          v += row;
        }
      }
      if (k > 0) _draw(canvas, v, k, paint, tinted: soft);
    }
  }
}
