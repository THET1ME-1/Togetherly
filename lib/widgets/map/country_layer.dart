import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/globe_math.dart';
import '../../models/pair_countries.dart';
import '../../services/map/country_shapes.dart';
import '../../services/map/globe_mesh.dart';
import 'country_colors.dart';
import 'globe_view.dart';

typedef _Fill = void Function(Paint paint);
typedef _Stroke = void Function(double width, Color color);

/// Страны на глобусе: нейтральная суша с границами и закрашенные страны,
/// приподнятые над ней кусочками пазла. Рисует [GlobePainter] между водой и
/// дугой; на развёртке в карту цвета тают, дальше их сменяют улицы.
class CountryLayer {
  const CountryLayer({
    required this.shapes,
    required this.kinds,
    required this.colors,
    this.lift = const {},
    this.selected,
    this.filter,
    this.hearts = 0,
  });

  final CountryShapes shapes;
  final Map<String, CountryKind> kinds;
  final CountryColors colors;

  /// Насколько страна уже поднялась, 0…1; нет в списке — поднята.
  final Map<String, double> lift;
  final String? selected;
  final CountryFilter? filter;

  /// Непрозрачность сердечек: видны, когда фото спрятаны.
  final double hearts;

  /// Ближе этого вершины сливаются: суша всего мира в кадре поворота — это
  /// тысячи отрезков короче точки.
  static const double _minStep = 2.2;

  /// Во сколько шагов скругление угла.
  static const double _soft = 2;

  static Path? pathOf(CountryShape c, GlobeScene scene, Rect screen, {double minStep = _minStep}) {
    Path? path;
    for (final ring in scene.radius < 700 ? c.onSphereFar : c.onSphere) {
      final List<Offset> pts;
      if (scene.unrolled) {
        pts = scene.transition!.screenLine(ring.points, alpha: scene.alpha);
      } else {
        final a = math.acos(ring.center.dot(scene.basis.c).clamp(-1.0, 1.0));
        if (a - ring.radius > math.pi / 2) continue;
        final src = a + ring.radius < math.pi / 2
            ? ring.points
            : clipRingToCap(ring.points, scene.basis, cosTheta: 0);
        pts = [for (final v in src) scene.project(v)];
      }
      if (pts.length < 3 || !_touches(pts, screen)) continue;
      path ??= Path()..fillType = PathFillType.evenOdd;
      addSoftRing(path, pts, minStep);
    }
    return path;
  }

  /// Контур мягкими дугами через середины отрезков: углы упрощённых границ
  /// иначе торчат (владелец 27.12.2026: «некрасивая карта с этими контурами»).
  static void addSoftRing(Path path, List<Offset> pts, double minStep) {
    final keep = <Offset>[pts.first];
    for (final p in pts) {
      final d = p - keep.last;
      if (d.dx.abs() + d.dy.abs() >= minStep) keep.add(p);
    }
    if (keep.length > 1 && (keep.last - keep.first).distance < minStep) keep.removeLast();
    if (keep.length < 3) {
      path.addPolygon(pts, true);
      return;
    }
    // Скругляем не дальше [_soft] от угла: длинная прямая граница остаётся
    // прямой, а не выгибается дугой.
    Offset toward(Offset from, Offset to) {
      final d = to - from, l = d.distance;
      return l == 0 ? from : from + d * (math.min(l / 2, minStep * _soft) / l);
    }

    final n = keep.length;
    final start = toward(keep.first, keep.last);
    path.moveTo(start.dx, start.dy);
    for (var i = 0; i < n; i++) {
      final p = keep[i], next = keep[(i + 1) % n];
      final out = toward(p, next), into = toward(next, p);
      path.quadraticBezierTo(p.dx, p.dy, out.dx, out.dy);
      path.lineTo(into.dx, into.dy);
    }
    path.close();
  }

  static bool _touches(List<Offset> pts, Rect screen) {
    var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
    for (final p in pts) {
      if (p.dx < l) l = p.dx;
      if (p.dx > r) r = p.dx;
      if (p.dy < t) t = p.dy;
      if (p.dy > b) b = p.dy;
    }
    return screen.overlaps(Rect.fromLTRB(l, t, r, b));
  }

  static Paint _line(double width, Color color) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeJoin = StrokeJoin.round
    ..color = color;

  /// Радиус кружка вместо страны, которой на шаре не разглядеть.
  static double _dot(GlobeScene s) => (s.radius / 90).clamp(3.4, 7.0);
  static bool _tiny(CountryShape c, GlobeScene s) => c.size * math.pi / 180 * s.radius < 5;

  void paint(Canvas canvas, GlobeScene scene, Size size, {required Color flatLand}) {
    final screen = (Offset.zero & size).inflate(40);
    final show = scene.unrolled ? (1 - scene.alpha * 1.4).clamp(0.0, 1.0) : 1.0;
    final mesh = shapes.mesh;
    if (mesh != null && !scene.unrolled && scene.radius <= GlobeMesh.maxRadius) {
      _paintMesh(canvas, scene, GlobeMeshFrame(scene.radius > GlobeMesh.farRadius ? mesh.$1 : mesh.$2, scene.basis, scene.radius, scene.sphereCenter, screen));
      return;
    }

    final paths = <CountryShape, Path>{};
    final land = Path()..fillType = PathFillType.evenOdd;
    for (final c in shapes.all) {
      final p = pathOf(c, scene, screen);
      if (p == null) continue;
      paths[c] = p;
      land.addPath(p, Offset.zero);
    }
    // Суша — одно спокойное пятно, без границ: обводка своим же цветом
    // закрывает щёлки, что оставляет скругление на стыках стран.
    final ground = Color.lerp(colors.land, flatLand, scene.landMix)!;
    canvas.drawPath(land, Paint()..color = ground);
    canvas.drawPath(
      land,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeJoin = StrokeJoin.round
        ..color = ground,
    );
    // Границы — тонкие и чуть темнее суши: видно, куда нажать, а карта
    // остаётся спокойной.
    if (show > .02) {
      canvas.drawPath(
        land,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = scene.radius < 260 ? .5 : .8
          ..strokeJoin = StrokeJoin.round
          ..color = colors.border.withValues(alpha: colors.border.a * show),
      );
    }
    if (show <= .02) return;

    final marked = [
      for (final e in paths.entries)
        if (kinds.containsKey(e.key.code) || e.key.code == selected) e,
    ]..sort((a, b) => scene.basis.depth(a.key.pin).compareTo(scene.basis.depth(b.key.pin)));
    if (show < 1) canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, show));
    for (final e in marked) {
      _country(
        canvas,
        scene,
        e.key,
        (p) => canvas.drawPath(e.value, p),
        (w, color) => canvas.drawPath(e.value, _line(w, color)),
      );
    }
    if (show < 1) canvas.restore();
  }

  /// Шар из готовых треугольников: так он поворачивается без пропусков кадров.
  /// Вид тот же, что у контуров ниже, — они остаются развёртке и крупному плану.
  void _paintMesh(Canvas canvas, GlobeScene scene, GlobeMeshFrame frame) {
    frame.fill(canvas, Paint()..color = colors.land);
    frame.stroke(canvas, [
      (width: 2.6, color: colors.land, soft: false),
      (width: scene.radius < 260 ? .5 : .8, color: colors.border, soft: true),
    ]);
    final marked = [
      for (final (i, c) in shapes.all.indexed)
        if (frame.sees(i) && (kinds.containsKey(c.code) || c.code == selected)) (i, c),
    ]..sort((a, b) => scene.basis.depth(a.$2.pin).compareTo(scene.basis.depth(b.$2.pin)));
    for (final (i, c) in marked) {
      _country(
        canvas,
        scene,
        c,
        (p) => frame.fill(canvas, p, only: i),
        (w, color) => frame.stroke(canvas, [(width: w, color: color, soft: true)], only: i),
      );
    }
    frame.dispose();
  }

  void _country(Canvas canvas, GlobeScene scene, CountryShape c, _Fill fill, _Stroke stroke) {
    final kind = kinds[c.code] ?? CountryKind.none;
    final picked = c.code == selected;
    final visible = scene.visible(c.pin) && (scene.unrolled || scene.basis.depth(c.pin) > .05);
    if (_tiny(c, scene)) {
      if (!visible) return;
      final at = scene.project(c.pin), r = _dot(scene);
      fill = (p) => canvas.drawCircle(at, r, p);
      stroke = (w, color) => canvas.drawCircle(at, r, _line(w, color));
    }
    final dim = filter != null && !filter!.shows(kind) && !picked;
    if (!kind.visited) {
      final tint = kind == CountryKind.none ? Color.lerp(colors.want, colors.land, .35)! : colors.want;
      final soft = Paint()..color = tint.withValues(alpha: dim ? .4 : 1);
      if (picked) {
        _raised(canvas, scene, fill, stroke, soft, colors.wantSide, 1.2);
      } else {
        fill(soft);
      }
      if (kind == CountryKind.wantBoth && !dim) _heart(canvas, scene, c, 1, colors.together, visible, always: true);
      return;
    }

    final top = Paint();
    if (kind == CountryKind.apart) {
      top.shader = colors.stripes(scene.sphereCenter, 9);
    } else {
      top.color = colors.of(kind);
    }
    if (dim) {
      canvas.saveLayer(null, Paint()..color = const Color(0x57000000));
      fill(top);
      canvas.restore();
      return;
    }
    final h = _raised(canvas, scene, fill, stroke, top, colors.sideOf(kind), (lift[c.code] ?? 1) * (picked ? 2.2 : 1));
    if (kind == CountryKind.together) _heart(canvas, scene, c, 1 + h, colors.heart, visible);
  }

  /// Толщина: тот же контур, раздвинутый от центра шара слоями. На развёртке
  /// в карту подъёма уже нет. Отдаёт, во сколько раз верх дальше от центра.
  double _raised(Canvas canvas, GlobeScene scene, _Fill fill, _Stroke stroke, Paint top, Color sideColor, double up) {
    final h = scene.unrolled ? 0.0 : up * 8 / math.max(scene.radius, 330);
    void at(double k, void Function() draw) {
      canvas.save();
      canvas.translate(scene.sphereCenter.dx, scene.sphereCenter.dy);
      canvas.scale(k);
      canvas.translate(-scene.sphereCenter.dx, -scene.sphereCenter.dy);
      draw();
      canvas.restore();
    }

    if (h > 0) {
      final side = Paint()..color = sideColor;
      final steps = math.max(4, (up * 4).round());
      for (var i = 0; i < steps; i++) {
        at(1 + h * i / steps, () => fill(side));
      }
    }
    at(1 + h, () {
      fill(top);
      // Светлая кромка отделяет соседние страны одного цвета.
      stroke(1, colors.edge);
    });
    return h;
  }

  void _heart(Canvas canvas, GlobeScene scene, CountryShape c, double k, Color color, bool visible, {bool always = false}) {
    final s = c.size * math.pi / 180 * scene.radius;
    final show = always ? 1.0 : hearts;
    if (show <= .02 || s < 17 || !visible || scene.unrolled) return;
    final p = scene.sphereCenter + (scene.project(c.pin) - scene.sphereCenter) * k;
    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.scale(math.min(1.7, s / 26));
    canvas.drawPath(kCountryHeart, Paint()..color = color.withValues(alpha: show));
    canvas.restore();
  }

  /// Страна под пальцем. Маленькую ловим по ближайшему значку (промах до 16
  /// точек), остальные — по границам.
  static CountryShape? hit(Offset at, GlobeScene scene, CountryShapes shapes) {
    if (scene.unrolled) return null;
    final q = (at - scene.sphereCenter) / scene.radius;
    final d2 = q.distanceSquared;
    if (d2 > 1) return null;
    CountryShape? best;
    var near = 16.0;
    for (final c in shapes.all) {
      if (c.neutral || c.size * math.pi / 180 * scene.radius > 14 || scene.basis.depth(c.pin) < .05) continue;
      final d = (scene.project(c.pin) - at).distance;
      if (d < near) {
        near = d;
        best = c;
      }
    }
    if (best != null) return best;
    final b = scene.basis;
    final v = b.e * q.dx + b.n * -q.dy + b.c * math.sqrt(1 - d2);
    return shapes.shapeAt(math.asin(v.z.clamp(-1.0, 1.0)) * 180 / math.pi, math.atan2(v.y, v.x) * 180 / math.pi, near: 25);
  }
}
