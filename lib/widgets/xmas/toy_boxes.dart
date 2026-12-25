import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../l10n/xmas_text.dart';
import '../../services/catalog_service.dart';
import '../../theme/profile_theme.dart';
import 'toy_box_art.dart';
import 'tree_stage.dart' show XtArt;

/// Коробки с игрушками под ёлкой (макет «Коробки под ёлкой», 29.11.2026,
/// принят владельцем; рисунок — порт `xmas_mock/boxes/boxes.js` мастерской).
///
/// Коробка на каждый раздел листа «Игрушки»: Шары, Ту, Фигурки. Изометрия
/// три четверти, линии «от руки». Из открытой коробки выглядывают до трёх
/// игрушек, которые лежат в запасе и ещё не висят на ёлке, крышка лежит на
/// них и покачивается, на бирке — сколько их всего. Когда всё повешено,
/// крышка закрыта и бирки нет. Нажатие: коробка приседает, крышка
/// поднимается, и экран открывает лист на её разделе.
///
/// Числа — в точках макета (экран 390×844, ёлка стороной 607,7): экран
/// умножает их на [k] от своей ёлки, и коробки растут вместе с ней.
class XtToyBoxSpec {
  const XtToyBoxSpec({
    required this.cat,
    required this.x,
    required this.y,
    required this.l,
    required this.w,
    required this.h,
    required this.tilt,
    required this.delay,
    required this.lit,
    required this.dark,
    required this.top,
    required this.inner,
    required this.innerDark,
    required this.ribbon,
    required this.ribbonDark,
    required this.pat,
    required this.patInk,
    required this.peek,
    this.twine = false,
  });

  /// Раздел листа «Игрушки».
  final String cat;

  /// Передний нижний угол коробки относительно середины ковра под ёлкой.
  final double x, y;
  final double l, w, h, tilt, delay;
  final Color lit, dark, top, inner, innerDark, ribbon, ribbonDark, patInk;
  final String pat;
  final bool twine;

  /// Места выглядывающих игрушек: сдвиг поперёк коробки и размер.
  final List<(double, double)> peek;
}

/// Середина ковра в макете — низ горшка ёлки: (195; 751,9) на экране 390×844.
const List<XtToyBoxSpec> kXtToyBoxes = [
  XtToyBoxSpec(
    cat: 'balls',
    x: 52 - 195,
    y: 762 - 751.9,
    l: 80,
    w: 60,
    h: 56,
    tilt: -2.2,
    delay: 0,
    lit: Color(0xFFE0483F),
    dark: Color(0xFFB5322C),
    top: Color(0xFFEC6B60),
    inner: Color(0xFF6B1E1A),
    innerDark: Color(0xFF43110F),
    ribbon: Color(0xFFF3C24F),
    ribbonDark: Color(0xFFC8962B),
    pat: 'dots',
    patInk: Color(0xFFFFE6E0),
    peek: [(-0.02, 52), (-0.36, 44), (0.33, 44)],
  ),
  // правее x ≈ 290 макета на рисунке комнаты уже кресло: коробки только на ковре
  XtToyBoxSpec(
    cat: 'figs',
    x: 216 - 195,
    y: 760 - 751.9,
    l: 80,
    w: 60,
    h: 56,
    tilt: 1.6,
    delay: -1.7,
    lit: Color(0xFFD4A36C),
    dark: Color(0xFFA87841),
    top: Color(0xFFE3BC8B),
    inner: Color(0xFF4F341B),
    innerDark: Color(0xFF33210F),
    ribbon: Color(0xFFF5EAD5),
    ribbonDark: Color(0xFFCDBA98),
    pat: 'stars',
    patInk: Color(0xFFA9763F),
    twine: true,
    peek: [(0.02, 52), (-0.36, 48), (0.36, 44)],
  ),
  XtToyBoxSpec(
    cat: 'tu',
    x: 148 - 195,
    y: 767 - 751.9,
    l: 52,
    w: 42,
    h: 40,
    tilt: 3,
    delay: -0.9,
    lit: Color(0xFF57AC88),
    dark: Color(0xFF3B8565),
    top: Color(0xFF75C3A1),
    inner: Color(0xFF1C4434),
    innerDark: Color(0xFF112C21),
    ribbon: Color(0xFFE9675C),
    ribbonDark: Color(0xFFB9473E),
    pat: 'flakes',
    patInk: Color(0xFFDDF4E8),
    peek: [(0, 50)],
  ),
];

/// Сторона ёлки в макете: от неё считается масштаб коробок.
const double kXtBoxesTreeSide = 607.68;

const Color _ink = Color(0xFF221A1C);
const double _sink = 0.27; // доля игрушки за передней стенкой

// ── изометрия: камера сверху на 24°, коробка повёрнута на 35° ──
final double _elev = 24 * math.pi / 180, _turn = 35 * math.pi / 180;
final Offset _ax = Offset(math.cos(_turn), -math.sin(_turn) * math.sin(_elev));
final Offset _bx = Offset(-math.sin(_turn), -math.cos(_turn) * math.sin(_elev));
final Offset _up = Offset(0, -math.cos(_elev));

Offset _add(Offset p, Offset v, [double k = 1]) => p + v * k;
Offset _mix(Offset a, Offset b, [double t = 0.5]) => Offset(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t);

/// Шум как в макете: одни и те же точки — одни и те же изгибы (целые 32 бита JS).
double _hash(double x, double y) {
  int i32(int v) => v.toSigned(32);
  var h = i32(i32((x * 7).round() * 73856093) ^ i32((y * 7).round() * 19349663));
  h = i32((h ^ (h.toUnsigned(32) >> 13)) * 1274126177);
  return (h ^ (h.toUnsigned(32) >> 16)).toUnsigned(32) / 4294967295;
}

/// Изгиб ребра одинаковый для обеих граней, которые его делят.
Offset _edgeCtrl(Offset a, Offset b) {
  final (p, q) = (a.dx < b.dx || (a.dx == b.dx && a.dy < b.dy)) ? (a, b) : (b, a);
  final len = (q - p).distance == 0 ? 1.0 : (q - p).distance;
  final n = Offset(-(q.dy - p.dy) / len, (q.dx - p.dx) / len);
  final off = (_hash(p.dx + q.dx, p.dy + q.dy) - 0.5) * math.min(4.2, len * 0.08);
  return _add(_mix(p, q), n, off);
}

/// Замкнутый контур «от руки»: рёбра чуть выгнуты, углы скруглены.
Path _hand(List<Offset> pts) {
  final n = pts.length;
  final s = <Offset>[], e = <Offset>[], c = <Offset>[];
  for (var i = 0; i < n; i++) {
    final a = pts[i], b = pts[(i + 1) % n];
    final d = (b - a).distance;
    final t = math.min(0.18, 3.2 / (d == 0 ? 1 : d));
    s.add(_mix(a, b, t));
    e.add(_mix(a, b, 1 - t));
    c.add(_edgeCtrl(a, b));
  }
  final p = Path()..moveTo(s[0].dx, s[0].dy);
  for (var i = 0; i < n; i++) {
    final j = (i + 1) % n;
    p.quadraticBezierTo(c[i].dx, c[i].dy, e[i].dx, e[i].dy);
    p.quadraticBezierTo(pts[j].dx, pts[j].dy, s[j].dx, s[j].dy);
  }
  return p..close();
}

/// Открытая линия «от руки».
Path _handLine(List<Offset> pts) {
  final p = Path()..moveTo(pts[0].dx, pts[0].dy);
  for (var i = 1; i < pts.length; i++) {
    final c = _edgeCtrl(pts[i - 1], pts[i]);
    p.quadraticBezierTo(c.dx, c.dy, pts[i].dx, pts[i].dy);
  }
  return p;
}

Paint _fill(Color c, [double opacity = 1]) => Paint()
  ..isAntiAlias = true
  ..color = opacity == 1 ? c : c.withValues(alpha: c.a * opacity);

Paint _stroke(Color c, double w, {double opacity = 1}) => Paint()
  ..isAntiAlias = true
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..color = opacity == 1 ? c : c.withValues(alpha: c.a * opacity);

/// Аффинная матрица SVG `matrix(u.x u.y v.x v.y o.x o.y)`.
Float64List _mat(Offset u, Offset v, Offset o) =>
    Float64List.fromList([u.dx, u.dy, 0, 0, v.dx, v.dy, 0, 0, 0, 0, 1, 0, o.dx, o.dy, 0, 1]);

/// Полоса ленты: от [base] вдоль [ax] на [len], шириной [w] поперёк по [bx].
List<Offset> _band(Offset base, Offset ax, double len, Offset bx, double w) {
  final a = _add(base, bx, -w / 2);
  return [a, _add(a, ax, len), _add(_add(a, ax, len), bx, w), _add(a, bx, w)];
}

/// Всё, что нужно нарисовать коробку: точки в координатах её поля.
class _BoxGeo {
  _BoxGeo(this.b, this.bi) {
    final l = b.l, w = b.w, h = b.h;
    minX = _bx.dx * w - 44;
    maxX = _ax.dx * l + 44;
    minY = _ax.dy * l + _bx.dy * w + _up.dy * h - 140;
    maxY = 16;
    o = Offset(-minX, -minY);
    Offset j(Offset p) =>
        Offset(p.dx + (_hash(p.dx + bi * 11, p.dy + 3) - 0.5) * 2.2, p.dy + (_hash(p.dx + 5, p.dy + bi * 7) - 0.5) * 1.6);
    p0 = o;
    final p1 = _add(p0, _ax, l), p3 = _add(p0, _bx, w), p2 = _add(p1, _bx, w);
    t0 = _add(p0, _up, h);
    final t1 = _add(p1, _up, h), t2 = _add(p2, _up, h), t3 = _add(p3, _up, h);
    bP0 = j(p0);
    bP1 = j(p1);
    bP2 = j(p2);
    bP3 = j(p3);
    bT0 = j(t0);
    bT1 = j(t1);
    bT2 = j(t2);
    bT3 = j(t3);
    rw = math.max(9, l * 0.15);
    cx = o.dx + (_ax.dx * l + _bx.dx * w) / 2;

    // крышка
    lidH = h * 0.28;
    const ov = 3.5;
    final ll = l + 2 * ov, lw = w + 2 * ov;
    lidL = ll;
    lidW = lw;
    final q0 = _add(_add(_add(t0, _ax, -ov), _bx, -ov), _up, -lidH * 0.62);
    final q1 = _add(q0, _ax, ll), q3 = _add(q0, _bx, lw), q2 = _add(q1, _bx, lw);
    qq0 = q0;
    bQ = [q0, q1, q2, q3].map(j).toList();
    bU = [q0, q1, q2, q3].map((p) => j(_add(p, _up, lidH))).toList();
    u0 = _add(q0, _up, lidH);
    lidCenter = _add(_add(u0, _ax, ll / 2), _bx, lw / 2);
  }

  final XtToyBoxSpec b;
  final int bi;
  late final double minX, maxX, minY, maxY, rw, cx, lidH, lidL, lidW;
  late final Offset o, p0, t0, bP0, bP1, bP2, bP3, bT0, bT1, bT2, bT3, qq0, u0, lidCenter;
  late final List<Offset> bQ, bU;

  Size get size => Size(maxX - minX, maxY - minY);
  List<Offset> get right => [bT0, bT1, bP1, bP0];
  List<Offset> get left => [bT3, bT0, bP0, bP3];
  List<Offset> get opening => [bT0, bT1, bT2, bT3];
  List<Offset> get lidRight => [bU[0], bU[1], bQ[1], bQ[0]];
  List<Offset> get lidLeft => [bU[3], bU[0], bQ[0], bQ[3]];
  List<Offset> get lidTop => [bU[0], bU[1], bU[2], bU[3]];

  /// Ось наклона крышки: её правый нижний угол.
  Offset get lidPivot => bQ[1];

  /// Высота переднего края коробки над точкой x: ломаная T3 → T0 → T1.
  double rimY(double x) {
    final (a, c) = x <= bT0.dx ? (bT3, bT0) : (bT0, bT1);
    final t = ((x - a.dx) / (c.dx - a.dx)).clamp(0.0, 1.0);
    return a.dy + (c.dy - a.dy) * t;
  }

  /// Середина дна проёма: от неё ряд выглядывающих игрушек.
  Offset get c0 => _add(_add(t0, _ax, b.l / 2), _bx, b.w / 2);

  Offset get tagAt => _add(_add(p0, _ax, b.l * 0.5 + rw / 2 + 6), _up, b.h * 0.68);
  Offset get knot => _add(_add(p0, _ax, b.l * 0.5 + rw * 0.3), _up, b.h * 0.93);

  /// Где нажатие считается по коробке: выпуклая оболочка тела, крышки,
  /// поднятой на [lift] (как она лежит сейчас), и банта над ней. Нижние
  /// ветки ёлки над коробкой остаются ёлке.
  Path hitArea(double lift) {
    final k = b.l / 72;
    final pts = <Offset>[
      bP0,
      bP1,
      bP2,
      bP3,
      bT0,
      bT1,
      bT2,
      bT3,
      for (final p in [...bQ, ...bU]) p.translate(0, -lift),
      lidCenter.translate(-26 * k, -19 * k - lift),
      lidCenter.translate(26 * k, -19 * k - lift),
    ]..sort((a, c) => a.dx != c.dx ? a.dx.compareTo(c.dx) : a.dy.compareTo(c.dy));
    double cross(Offset o, Offset a, Offset c) => (a.dx - o.dx) * (c.dy - o.dy) - (a.dy - o.dy) * (c.dx - o.dx);
    final lower = <Offset>[], upper = <Offset>[];
    for (final p in pts) {
      while (lower.length >= 2 && cross(lower[lower.length - 2], lower.last, p) <= 0) {
        lower.removeLast();
      }
      lower.add(p);
    }
    for (final p in pts.reversed) {
      while (upper.length >= 2 && cross(upper[upper.length - 2], upper.last, p) <= 0) {
        upper.removeLast();
      }
      upper.add(p);
    }
    return Path()..addPolygon([...lower.sublist(0, lower.length - 1), ...upper.sublist(0, upper.length - 1)], true);
  }
}

// Узоры граней — плиткой-обоями (ImageShader), одной командой на грань.
// 29.11.2026: прежде каждая грань рисовалась сотнями кружков, звёзд и полос
// штриховки, а крышка, бант и бирка покачиваются — готовой картинкой их не
// взять, и тысячи фигур перерисовывались каждый кадр: кадр экрана ёлки
// стоил видеочипу 34 мс при 8,3 мс на обновление экрана 120 Гц.

/// Во сколько раз плитка узора подробнее единиц коробки: коробка на экране
/// около трёх точек на единицу, с запасом.
const double _tileScale = 4;

final Map<String, ui.Image> _tiles = {};

/// Плитка узора [pat] цвета [ink]: одна клетка повтора в [_tileScale] раз крупнее.
ui.Image _patternTile(String pat, Color ink) {
  final key = '$pat|${ink.toARGB32()}';
  final hit = _tiles[key];
  if (hit != null) return hit;
  final (w, h) = switch (pat) {
    'dots' => (13.0, 13.0),
    'flakes' => (15.0, 15.0),
    'hatch' => (4.6, 4.6),
    _ => (17.0, 16.0),
  };
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..scale(_tileScale);
  switch (pat) {
    case 'dots':
      final p = _fill(ink);
      c.drawCircle(const Offset(3.5, 3.5), 2.3, p);
      c.drawCircle(const Offset(10, 10), 2.3, p);
    case 'flakes':
      c.drawPath(
        Path()
          ..moveTo(4, 1)
          ..lineTo(4, 7)
          ..moveTo(1.4, 2.5)
          ..lineTo(6.6, 5.5)
          ..moveTo(1.4, 5.5)
          ..lineTo(6.6, 2.5),
        _stroke(ink, 1.2),
      );
      c.drawPath(
        Path()
          ..moveTo(11.5, 8.5)
          ..lineTo(11.5, 13.5)
          ..moveTo(9.3, 9.7)
          ..lineTo(13.7, 12.3)
          ..moveTo(9.3, 12.3)
          ..lineTo(13.7, 9.7),
        _stroke(ink, 1.2, opacity: 0.8),
      );
    case 'hatch':
      c.drawRect(const Rect.fromLTWH(0, 0, 1.4, 4.6), _fill(ink, 0.26));
    default: // звёзды
      c.drawPath(
        Path()
          ..moveTo(5, 1.2)
          ..lineTo(6.2, 3.8)
          ..lineTo(9, 4.1)
          ..lineTo(6.9, 6)
          ..lineTo(7.5, 8.8)
          ..lineTo(5, 7.4)
          ..lineTo(2.5, 8.8)
          ..lineTo(3.1, 6)
          ..lineTo(1, 4.1)
          ..lineTo(3.8, 3.8)
          ..close(),
        _fill(ink, 0.7),
      );
      c.drawCircle(const Offset(13, 12), 1.5, _fill(ink, 0.6));
  }
  final pic = rec.endRecording();
  final img = pic.toImageSync((w * _tileScale).round(), (h * _tileScale).round());
  pic.dispose();
  return _tiles[key] = img;
}

/// Залить [clip] плиткой [tile], положенной матрицей [mat] (пространство
/// узора → координаты коробки).
void _tilePaint(Canvas c, Path clip, ui.Image tile, Float64List mat) {
  final m = Matrix4.fromFloat64List(mat)..scaleByDouble(1 / _tileScale, 1 / _tileScale, 1, 1);
  c.drawPath(
    clip,
    Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.medium
      ..shader = ImageShader(tile, TileMode.repeated, TileMode.repeated, m.storage),
  );
}

/// Узор грани: горошек, звёзды или снежинки в плоскости грани.
void _pattern(Canvas c, XtToyBoxSpec b, Path clip, Float64List mat) => _tilePaint(c, clip, _patternTile(b.pat, b.patInk), mat);

/// Штриховка тени: косые полосы под 40°.
void _hatch(Canvas c, Path clip) {
  final a = 40 * math.pi / 180;
  _tilePaint(
    c,
    clip,
    _patternTile('hatch', _ink),
    Float64List.fromList([math.cos(a), math.sin(a), 0, 0, -math.sin(a), math.cos(a), 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
  );
}

void _dashed(Canvas c, Path path, Paint paint) {
  for (final m in path.computeMetrics()) {
    for (var d = 0.0; d < m.length; d += 5.6) {
      c.drawPath(m.extractPath(d, math.min(d + 3, m.length)), paint);
    }
  }
}

/// Дно: тень на полу, проём и задняя стенка изнутри.
class _BackPainter extends CustomPainter {
  _BackPainter(this.g);
  final _BoxGeo g;

  @override
  void paint(Canvas c, Size size) {
    final b = g.b;
    c.drawPath(
      _hand([g.bP0 + const Offset(2, 5), g.bP1 + const Offset(9, 2), g.bP2 + const Offset(6, -2), g.bP3 + const Offset(-8, 1)]),
      _fill(const Color(0xFF0B0705), 0.42)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    final opening = _hand(g.opening);
    c.drawPath(opening, _fill(b.innerDark));
    c.save();
    c.clipPath(opening);
    c.drawPath(_hand([g.bT3, g.bT2, _add(g.bT2, _up, -b.h), _add(g.bT3, _up, -b.h)]), _fill(b.inner));
    c.drawPath(
      _handLine([g.bT3 + const Offset(3, 4), g.bT2 + const Offset(0, 5), g.bT1 + const Offset(-3, 4)]),
      _stroke(const Color(0xFF000000), 3, opacity: 0.25),
    );
    c.restore();
    c.drawPath(opening, _stroke(_ink, 2.3));
  }

  @override
  bool shouldRepaint(_BackPainter old) => old.g != g;

  @override
  bool? hitTest(Offset position) => false;
}

/// Передние стенки с узором, лентой и бликами: закрывают низ игрушек.
class _FrontPainter extends CustomPainter {
  _FrontPainter(this.g);
  final _BoxGeo g;

  @override
  void paint(Canvas c, Size size) {
    final b = g.b, p0 = g.p0, h = b.h, rw = g.rw;
    final left = _hand(g.left), right = _hand(g.right);
    c.save();
    c.clipPath(left);
    c.drawPath(left, _fill(b.dark));
    _pattern(c, b, left, _mat(_bx, const Offset(0, 1), p0));
    _hatch(c, left);
    c.drawPath(_hand(_band(_add(p0, _bx, b.w / 2), _up, h + 2, _bx, rw)), _fill(b.ribbonDark));
    if (b.twine) {
      _dashed(c, _handLine([_add(_add(p0, _bx, b.w / 2), _up, 1), _add(_add(p0, _bx, b.w / 2), _up, h)]), _stroke(b.ribbon, 1.4));
    }
    c.restore();
    c.save();
    c.clipPath(right);
    c.drawPath(right, _fill(b.lit));
    _pattern(c, b, right, _mat(_ax, const Offset(0, 1), p0));
    c.drawPath(_hand(_band(_add(p0, _ax, b.l / 2), _up, h + 2, _ax, rw)), _fill(b.ribbon));
    _hatch(c, _hand(_band(_add(p0, _ax, b.l / 2 + rw * 0.18), _up, h + 2, _ax, rw * 0.36)));
    if (b.twine) {
      _dashed(
        c,
        _handLine([_add(_add(p0, _ax, b.l / 2), _up, 1), _add(_add(p0, _ax, b.l / 2), _up, h)]),
        _stroke(b.ribbonDark, 1.4),
      );
    }
    c.restore();
    c.drawPath(left, _stroke(_ink, 2.6));
    c.drawPath(right, _stroke(_ink, 2.6));
    c.drawPath(
      _handLine([g.bT3 + const Offset(3, 3.4), g.bT0 + const Offset(0, 3.6), g.bT1 + const Offset(-4, 3.2)]),
      _stroke(const Color(0xFFFFFFFF), 2, opacity: 0.5),
    );
    c.drawPath(
      _handLine([_add(_add(g.bP0, _ax, 5), _up, h - 9), _add(_add(g.bP0, _ax, 5), _up, h - 17)]),
      _stroke(const Color(0xFFFFFFFF), 2.2, opacity: 0.45),
    );
  }

  @override
  bool shouldRepaint(_FrontPainter old) => old.g != g;

  @override
  bool? hitTest(Offset position) => false;
}

/// Ничего не рисует: решает, попало ли нажатие в коробку.
/// Игрушка, выглядывающая из коробки, в свете сцены: картинка маленькая,
/// отдельный слой фильтра ей дёшев.
Widget _toned(ColorFilter? tone, Widget child) => tone == null ? child : ColorFiltered(colorFilter: tone, child: child);

/// Качающаяся часть коробки (крышка, бирка, бант) готовой картинкой.
///
/// 29.11.2026: под меняющимся поворотом видеочип не берёт слой из кэша и
/// рисовал крышки с узорами, бирки и банты трёх коробок вектором в каждом
/// кадре — 19 из 24 мс кадра экрана ёлки (замер выключателями на телефоне,
/// бюджет 120 Гц — 8,3 мс). Картинка делается один раз на размер и дальше
/// только поворачивается.
class _Baked extends CustomPainter {
  _Baked(this.part, this.inner, this.px, this.tone, {this.now = false}) : super(repaint: XtToyBoxArt.ready);
  final String part;
  final CustomPainter inner;

  /// Вечерний свет сцены в точке коробки (`xtEveningToneMatrix`): ложится
  /// при рисовании готовой картинки, без отдельного слоя.
  final ColorFilter? tone;

  /// Точек экрана на единицу коробки.
  final double px;

  /// Нарисовать в этом же кадре, не ждать файла.
  final bool now;

  @override
  void paint(Canvas canvas, Size size) {
    final img = now ? XtToyBoxArt.now(part, inner, size, px) : XtToyBoxArt.take(part, inner, size, px);
    if (img == null) return;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(-size.width * XtToyBoxArt.pad, -size.height * XtToyBoxArt.pad, img.width / px, img.height / px),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = tone,
    );
  }

  // Касание ловит только оболочка коробки (`_HitPainter`), иначе поле
  // картинки с запасом закрыло бы нижние ветки ёлки.
  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_Baked old) => old.part != part || old.px != px || old.tone != tone;
}

/// Точка коробки (в её точках макета) → место на холсте ёлки −8…108.
///
/// Экран ставит середину ковра в (50, 101,5) ёлки, а коробку — на
/// `ковёр + spec·kb − corner`, где kb = сторона ёлки / [kXtBoxesTreeSide].
Offset _boxToTree(_BoxGeo g, Offset local) =>
    const Offset(50, 101.5) + (Offset(g.b.x, g.b.y) - g.o + local) * (116 / kXtBoxesTreeSide);

/// Закрывает ли какая-нибудь коробка точку ёлки [units] (холст −8…108): там
/// нажатие достаётся коробке, и игрушку, повешенную за ней, было не взять
/// (01.12.2026, «он не зацепляется, вместо него открывается коробка»).
bool xtUnderBox(Offset units) {
  for (var i = 0; i < kXtToyBoxes.length; i++) {
    final g = _BoxGeo(kXtToyBoxes[i], i);
    final local = (units - const Offset(50, 101.5)) * (kXtBoxesTreeSide / 116) - Offset(g.b.x, g.b.y) + g.o;
    if (g.hitArea(0).contains(local)) return true;
  }
  return false;
}

class _HitPainter extends CustomPainter {
  _HitPainter(this.g, this.lift, this.yields);
  final _BoxGeo g;
  final double lift;

  /// Отдать ли нажатие ёлке: под пальцем висящая игрушка (место на ёлке).
  final bool Function(Offset units)? yields;

  @override
  void paint(Canvas c, Size size) {}

  @override
  bool shouldRepaint(_HitPainter old) => false;

  @override
  bool? hitTest(Offset position) =>
      g.hitArea(lift).contains(position) && !(yields?.call(_boxToTree(g, position)) ?? false);
}

/// Верёвочка бирки: от ленты к дырочке.
class _StringPainter extends CustomPainter {
  _StringPainter(this.g);
  final _BoxGeo g;

  @override
  void paint(Canvas c, Size size) {
    final hole = _add(g.tagAt, _ax, 4);
    c.drawPath(_handLine([g.knot, _mix(g.knot, hole) + const Offset(1, 3), hole]), _stroke(_ink, 1.4));
  }

  @override
  bool shouldRepaint(_StringPainter old) => old.g != g;

  @override
  bool? hitTest(Offset position) => false;
}

/// Бирка с числом игрушек в запасе, в плоскости правой стенки.
class _TagPainter extends CustomPainter {
  _TagPainter(this.g, this.count);
  final _BoxGeo g;
  final int count;

  static double tagW(int count) => count > 9 ? 26 : 22;

  @override
  void paint(Canvas c, Size size) {
    final w = tagW(count);
    final p = Path()
      ..moveTo(2, -1)
      ..lineTo(w, -1)
      ..quadraticBezierTo(w + 2, -1, w + 2, 2)
      ..lineTo(w + 2, 14)
      ..quadraticBezierTo(w + 2, 17, w, 17)
      ..lineTo(2, 17)
      ..quadraticBezierTo(-1, 17, -1, 14)
      ..lineTo(-3, 8)
      ..lineTo(-1, 2)
      ..quadraticBezierTo(-1, -1, 2, -1)
      ..close();
    c.drawPath(p, _fill(const Color(0xFFFFF8EE)));
    c.drawPath(p, _stroke(_ink, 1.8));
    c.drawCircle(const Offset(3.2, 8), 1.6, _fill(_ink));
    final tp = TextPainter(
      text: TextSpan(
        text: '$count',
        style: const TextStyle(
          fontFamily: ProfileTheme.displayFont,
          fontWeight: FontWeight.w800,
          fontSize: 10.5,
          color: _ink,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // базовая линия на 12,6, середина по ширине бирки, как в макете
    tp.paint(c, Offset((w + 6) / 2 - tp.width / 2, 12.6 - tp.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_TagPainter old) => old.g != g || old.count != count;

  @override
  bool? hitTest(Offset position) => false;
}

/// Крышка: стенки, верх с узором, лента крест-накрест.
class _LidPainter extends CustomPainter {
  _LidPainter(this.g);
  final _BoxGeo g;

  @override
  void paint(Canvas c, Size size) {
    final b = g.b, rw = g.rw, q0 = g.qq0, u0 = g.u0;
    final lidT = _hand(g.lidTop), lidR = _hand(g.lidRight), lidL = _hand(g.lidLeft);
    c.drawPath(lidL, _fill(b.dark));
    _pattern(c, b, lidL, _mat(_bx, const Offset(0, 1), q0));
    _hatch(c, lidL);
    c.drawPath(lidR, _fill(b.lit));
    _pattern(c, b, lidR, _mat(_ax, const Offset(0, 1), q0));
    c.drawPath(lidT, _fill(b.top));
    _pattern(c, b, lidT, _mat(_ax, _bx, u0));
    c.save();
    c.clipPath(lidT);
    c.drawPath(_hand(_band(_add(u0, _bx, g.lidW / 2), _ax, g.lidL, _bx, rw)), _fill(b.ribbon));
    c.drawPath(_hand(_band(_add(u0, _ax, g.lidL / 2), _bx, g.lidW, _ax, rw)), _fill(b.ribbon));
    c.restore();
    c.save();
    c.clipPath(lidR);
    c.drawPath(_hand(_band(_add(q0, _ax, g.lidL / 2), _up, g.lidH + 2, _ax, rw)), _fill(b.ribbon));
    c.restore();
    c.save();
    c.clipPath(lidL);
    c.drawPath(_hand(_band(_add(q0, _bx, g.lidW / 2), _up, g.lidH + 2, _bx, rw)), _fill(b.ribbonDark));
    c.restore();
    c.drawPath(lidT, _stroke(_ink, 2.3));
    c.drawPath(lidR, _stroke(_ink, 2.5));
    c.drawPath(lidL, _stroke(_ink, 2.5));
    final u = g.bU;
    c.drawPath(
      _handLine([u[3] + const Offset(2, 2.4), u[0] + const Offset(0, 2.6), u[1] + const Offset(-3, 2.2)]),
      _stroke(const Color(0xFFFFFFFF), 1.8, opacity: 0.55),
    );
  }

  @override
  bool shouldRepaint(_LidPainter old) => old.g != g;

  @override
  bool? hitTest(Offset position) => false;
}

/// Бант на крышке: две петли, два хвоста, узелок.
class _BowPainter extends CustomPainter {
  _BowPainter(this.g);
  final _BoxGeo g;

  @override
  void paint(Canvas c, Size size) {
    final b = g.b, ctr = g.lidCenter, k = b.l / 72;
    Offset p(double x, double y) => Offset(ctr.dx + x * k, ctr.dy + y * k);
    final edge = _stroke(_ink, 2);
    void shape(Path path, Color col) {
      c.drawPath(path, _fill(col));
      c.drawPath(path, edge);
    }

    Path poly(List<Offset> pts) => Path()..addPolygon(pts, true);
    shape(poly([p(-2, 1), p(-12, 15), p(-8, 13.5), p(-5.5, 17), p(1, 2)]), b.ribbonDark);
    shape(poly([p(2, 1), p(13, 14), p(9, 12.8), p(7, 16.5), p(-1, 2)]), b.ribbon);
    Path loop(List<double> v) {
      final a = p(v[0], v[1]), b1 = p(v[2], v[3]), b2 = p(v[4], v[5]), d = p(v[6], v[7]);
      final e1 = p(v[8], v[9]), e2 = p(v[10], v[11]), o = p(0, 0);
      return Path()
        ..moveTo(o.dx, o.dy)
        ..cubicTo(a.dx, a.dy, b1.dx, b1.dy, b2.dx, b2.dy)
        ..cubicTo(d.dx, d.dy, e1.dx, e1.dy, e2.dx, e2.dy)
        ..close();
    }

    shape(loop([-6, -17, -27, -19, -25, -6, -24, 1, -11, 3, 0, 0]), b.ribbon);
    shape(loop([7, -16, 26, -17, 24, -5, 23, 2, 11, 3, 0, 0]), b.ribbon);
    Path curve(Offset a, Offset m, Offset e) => Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(m.dx, m.dy, e.dx, e.dy);
    c.drawPath(curve(p(-3, -1), p(-13, -9), p(-20, -8)), _stroke(b.ribbonDark, 1.7));
    c.drawPath(curve(p(3, -1), p(12, -8), p(19, -7)), _stroke(b.ribbonDark, 1.7));
    c.drawPath(curve(p(-19, -14), p(-13, -16), p(-8, -12)), _stroke(const Color(0xFFFFFFFF), 1.6, opacity: 0.7));
    final knot = Rect.fromCenter(center: p(0, 0.5), width: 9.2 * k, height: 7.8 * k);
    c.drawOval(knot, _fill(b.ribbonDark));
    c.drawOval(knot, edge);
  }

  @override
  bool shouldRepaint(_BowPainter old) => old.g != g;

  @override
  bool? hitTest(Offset position) => false;
}

/// Плавный вдох-выдох CSS `ease-in-out` по кругу: 0 → 1 → 0 за [period].
double _breath(double t, double period, double delay) {
  final ph = ((t - delay) / period) % 1;
  return 0.5 - 0.5 * math.cos(ph * math.pi * 2);
}

/// Коробка под ёлкой. [free] — игрушки раздела в запасе (ключ → штук);
/// [open] — крышка поднята (лист раздела открыт или открывается);
/// [clock] — секунды общих часов фоновых анимаций (null — коробка стоит).
class XtToyBox extends StatefulWidget {
  const XtToyBox({
    super.key,
    required this.spec,
    required this.index,
    required this.k,
    required this.free,
    required this.open,
    required this.onTap,
    this.clock,
    this.tone,
    this.yields,
  });

  final XtToyBoxSpec spec;
  final int index;
  final double k;
  final List<String> free;
  final bool open;
  final VoidCallback onTap;
  final ValueListenable<double>? clock;

  /// Вечерний свет сцены в точке коробки — матрица `xtEveningToneMatrix`;
  /// null — коробка в своих цветах (без вечернего света).
  final List<double>? tone;

  /// Нажатие в этой точке ёлки (холст −8…108) уходит ёлке, а не коробке:
  /// там висит игрушка. null — коробка ловит всю себя.
  final bool Function(Offset units)? yields;

  /// Поле коробки в точках экрана и где в нём передний нижний угол.
  static ({Size size, Offset corner}) frame(XtToyBoxSpec spec, int index, double k) {
    final g = _BoxGeo(spec, index);
    return (size: g.size * k, corner: g.o * k);
  }

  @override
  State<XtToyBox> createState() => _XtToyBoxState();
}

class _XtToyBoxState extends State<XtToyBox> with TickerProviderStateMixin {
  late _BoxGeo _g = _BoxGeo(widget.spec, widget.index);
  late final AnimationController _lid = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    value: widget.open ? 1 : 0,
  );
  late final AnimationController _squash = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));

  static const _decel = Cubic(0.05, 0.7, 0.1, 1);

  /// Часы, которые стоят: без анимаций коробка не шевелится.
  static final ValueNotifier<double> _stillClock = ValueNotifier(0);

  @override
  void didUpdateWidget(XtToyBox old) {
    super.didUpdateWidget(old);
    if (old.spec != widget.spec || old.index != widget.index) _g = _BoxGeo(widget.spec, widget.index);
    if (old.open != widget.open) {
      widget.open ? _lid.animateTo(1, curve: _decel) : _lid.animateBack(0, curve: _decel);
    }
  }

  @override
  void dispose() {
    _lid.dispose();
    _squash.dispose();
    super.dispose();
  }

  void _tap() {
    _squash.forward(from: 0);
    widget.onTap();
  }

  /// Крышка: лежит на игрушках (приподнята и наклонена) или закрыта; открытая —
  /// выше и круче. Поворот вокруг правого нижнего угла крышки.
  /// На сколько игрушки приподняли крышку: над краем торчит (1 − [_sink])
  /// их роста, крышка лежит на макушках.
  double _lift() {
    final shown = math.min(widget.spec.peek.length, widget.free.length);
    if (shown == 0) return 0;
    final tall = widget.spec.peek.take(shown).map((p) => p.$2).reduce(math.max);
    return (tall * (1 - _sink) * 0.6 + _g.lidH * 0.62).roundToDouble();
  }

  Matrix4 _lidMatrix(double open, double idle) {
    final has = widget.free.isNotEmpty;
    final up = _lift();
    final (rx, ry, rr) = has ? (0.0, -up, -9.0) : (0.0, 0.0, 1.2);
    final (ox, oy, or) = has ? (-3.0, -up - 28, -14.0) : (-2.0, -30.0, -12.0);
    final x = rx + (ox - rx) * open, y = ry + (oy - ry) * open, r = rr + (or - rr) * open;
    final pv = _g.lidPivot;
    // покачивание на игрушках: вверх на 2,6 и наклон на −1,3°
    final iy = has ? -2.6 * idle : 0.0, ir = has ? -1.3 * idle : 0.0;
    return Matrix4.identity()
      ..translateByDouble(pv.dx + x, pv.dy + y, 0, 1)
      ..rotateZ(r * math.pi / 180)
      ..translateByDouble(0, iy, 0, 1)
      ..rotateZ(ir * math.pi / 180)
      ..translateByDouble(-pv.dx, -pv.dy, 0, 1);
  }

  @override
  Widget build(BuildContext context) {
    final g = _g, b = widget.spec;
    final shown = [for (var i = 0; i < math.min(b.peek.length, widget.free.length); i++) i];
    final count = widget.free.length;
    final has = count > 0;
    final clock = widget.clock ?? _stillClock;
    final still = widget.clock == null;
    final name = xt('xt.cat.${b.cat}');

    // ряд игрушек поперёк коробки, дальние раньше
    final peeks = [
      for (final i in shown) (i, _add(_add(g.c0, _ax, b.peek[i].$1 * b.l * 0.62), _bx, -b.peek[i].$1 * b.w * 0.62), b.peek[i].$2),
    ]..sort((a, c) => a.$2.dy.compareTo(c.$2.dy));

    final tone = widget.tone == null ? null : ColorFilter.matrix(widget.tone!);

    // [px] — точек экрана на единицу коробки: части коробки готовятся
    // картинкой этой чёткости и при рисовании берут свет сцены [tone].
    Widget sceneFor(double px) {
      Widget baked(String part, CustomPainter p) => CustomPaint(painter: _Baked('${b.cat}|$part', p, px, tone));
      Widget layer(String part, CustomPainter p) => Positioned.fill(child: RepaintBoundary(child: baked(part, p)));

      final body = Stack(
        clipBehavior: Clip.none,
        children: [
          layer('back', _BackPainter(g)),
          for (final (i, at, s) in peeks)
            Positioned(
              left: at.dx - s / 2,
              top: g.rimY(at.dx) + s * _sink - s,
              width: s,
              height: s,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: Listenable.merge([clock, _lid]),
                  builder: (context, child) {
                    final v = still ? 0.0 : _breath(clock.value, 2.8, b.delay - i * 0.45);
                    final r = (i.isOdd ? -1.8 : 1.6) * v * math.pi / 180;
                    return Transform(
                      alignment: Alignment.bottomCenter,
                      transform: Matrix4.identity()
                        ..translateByDouble(0, -3.2 * v - 10 * Curves.easeOut.transform(_lid.value), 0, 1)
                        ..rotateZ(r),
                      child: child,
                    );
                  },
                  // xt_peek — рамка листа до 30.11.2026: место в коробке
                  // рассчитано на неё, а у xt_pick теперь рамка по краям
                  // игрушки (низ больше не обрезан), и из коробки торчал бы
                  // лишь краешек.
                  child: _toned(tone, XtArt('xt_peek_${widget.free[i]}', side: s, still: true)),
                ),
              ),
            ),
          layer('front', _FrontPainter(g)),
          if (has) ...[
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _lid,
                builder: (context, child) => Opacity(opacity: 1 - _lid.value, child: child),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    layer('string', _StringPainter(g)),
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: clock,
                        builder: (context, child) {
                          final v = still ? 0.5 : _breath(clock.value, 3.6, b.delay);
                          final w = _TagPainter.tagW(count);
                          final pivot = Offset(-3 + 0.12 * (w + 5), 8);
                          final m = Matrix4.fromFloat64List(_mat(_ax, const Offset(0, 1), g.tagAt))
                            ..translateByDouble(pivot.dx, pivot.dy, 0, 1)
                            ..rotateZ((-4 + 9 * v) * math.pi / 180)
                            ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);
                          return Transform(transform: m, child: child);
                        },
                        child: CustomPaint(painter: _Baked('${b.cat}|tag$count', _TagPainter(g, count), px, tone, now: true)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge([clock, _lid]),
              builder: (context, child) {
                final idle = still ? 0.0 : _breath(clock.value, 2.8, b.delay);
                return Transform(transform: _lidMatrix(_lid.value, idle), child: child);
              },
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(child: baked('lid', _LidPainter(g))),
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: clock,
                      builder: (context, child) {
                        final v = still ? 0.5 : _breath(clock.value, 3.2, b.delay);
                        final k = b.l / 72, c = g.lidCenter;
                        // середина банта по ширине и 70% по высоте его поля
                        final pivot = Offset(c.dx - 0.5 * k, c.dy + (-19 + 0.7 * 36) * k);
                        final m = Matrix4.identity()
                          ..translateByDouble(pivot.dx, pivot.dy, 0, 1)
                          ..rotateZ((-2.5 + 5 * v) * math.pi / 180)
                          ..scaleByDouble(1 + 0.03 * v, 1 + 0.03 * v, 1, 1)
                          ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);
                        return Transform(transform: m, child: child);
                      },
                      child: baked('bow', _BowPainter(g)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned.fill(child: CustomPaint(painter: _HitPainter(g, _lift(), widget.yields))),
        ],
      );

      final squashOrigin = Offset(g.cx, g.o.dy);
      final scene = Transform(
        // наклон коробки на полу вокруг её низа
        transform: Matrix4.identity()
          ..translateByDouble(squashOrigin.dx, squashOrigin.dy, 0, 1)
          ..rotateZ(b.tilt * math.pi / 180)
          ..translateByDouble(-squashOrigin.dx, -squashOrigin.dy, 0, 1),
        child: AnimatedBuilder(
          animation: _squash,
          builder: (context, child) {
            // приседание: 38% хода — 1,04 × 0,93, потом обратно
            final t = _squash.value;
            final f = t == 0 || t == 1 ? 0.0 : (t < 0.38 ? _decel.transform(t / 0.38) : 1 - _decel.transform((t - 0.38) / 0.62));
            return Transform(
              transform: Matrix4.identity()
                ..translateByDouble(squashOrigin.dx, squashOrigin.dy, 0, 1)
                ..scaleByDouble(1 + 0.04 * f, 1 - 0.07 * f, 1, 1)
                ..translateByDouble(-squashOrigin.dx, -squashOrigin.dy, 0, 1),
              child: child,
            );
          },
          child: body,
        ),
      );
      return scene;
    }

    return Semantics(
      button: true,
      label: has ? xt('xt.boxFree', {'name': name, 'n': count}) : xt('xt.boxEmpty', {'name': name}),
      child: GestureDetector(
        behavior: HitTestBehavior.deferToChild,
        onTap: _tap,
        child: LayoutBuilder(
          builder: (context, c) => FittedBox(
            fit: BoxFit.fill,
            child: SizedBox.fromSize(
              size: g.size,
              child: _WhenDrawn(
                parts: _boxParts(b, g),
                px: XtToyBoxArt.round(c.maxWidth / g.size.width * MediaQuery.devicePixelRatioOf(context)),
                builder: sceneFor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Части коробки, которые рисуются один раз на размер.
List<(String, CustomPainter, Size)> _boxParts(XtToyBoxSpec b, _BoxGeo g) => [
      ('${b.cat}|back', _BackPainter(g), g.size),
      ('${b.cat}|front', _FrontPainter(g), g.size),
      ('${b.cat}|string', _StringPainter(g), g.size),
      ('${b.cat}|lid', _LidPainter(g), g.size),
      ('${b.cat}|bow', _BowPainter(g), g.size),
    ];

/// Заготовить коробки экрана ёлки, пока человек на главной. [side] — сторона
/// ёлки на том экране.
Future<void> xtPrepareBoxes({required double side, required double dpr}) async {
  final px = XtToyBoxArt.round(side / kXtBoxesTreeSide * dpr);
  for (var i = 0; i < kXtToyBoxes.length; i++) {
    await XtToyBoxArt.prepare(_boxParts(kXtToyBoxes[i], _BoxGeo(kXtToyBoxes[i], i)), px);
  }
}

/// Коробка проявляется целиком, когда готовы все её части: иначе крышка
/// вставала бы раньше стенок.
class _WhenDrawn extends StatelessWidget {
  const _WhenDrawn({required this.parts, required this.px, required this.builder});
  final List<(String, CustomPainter, Size)> parts;
  final double px;
  final Widget Function(double px) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: XtToyBoxArt.ready,
        child: builder(px),
        builder: (context, _, child) {
          var all = true;
          for (final (part, inner, size) in parts) {
            if (XtToyBoxArt.take(part, inner, size, px) == null) all = false;
          }
          return AnimatedOpacity(
            opacity: all ? 1 : 0,
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            child: child,
          );
        },
      );
}

/// Игрушки раздела [cat] в запасе: по штуке на каждую, сначала те, которых
/// больше, — они и выглядывают из коробки.
List<String> xtBoxFree(String cat, Map<String, int> free) {
  final keys = [
    for (final e in free.entries)
      if (e.value > 0 && CatalogService.instance.xmasToy(e.key)?.cat == cat) e,
  ]..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
  return [
    for (final e in keys)
      for (var i = 0; i < e.value; i++) e.key,
  ];
}
