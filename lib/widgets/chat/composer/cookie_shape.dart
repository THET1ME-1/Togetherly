import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_new_shapes/material_new_shapes.dart';

import '../../connect_expressive.dart' show fitPathToSize;

/// Круг ↔ «печенька» на девять зубцов — та же семья форм M3, что у подарков
/// и комнаты. [cookie] 0 — круг, 1 — печенька, между — перетекание.
final Morph _circleToCookie = Morph(MaterialShapes.circle, MaterialShapes.cookie9Sided);

/// Готовые пути крайних форм по размеру: в покое кнопка не пересчитывает
/// форму каждый кадр.
final Map<String, Path> _pathCache = {};

/// Путь формы, вписанный в [size] и повёрнутый на [turns] оборота вокруг
/// центра.
Path cookiePath(Size size, double cookie, double turns) {
  final c = cookie.clamp(0.0, 1.0);
  final edge = c == 0 || c == 1;
  final key = '${size.width}x${size.height}:$c';
  Path base;
  if (edge && _pathCache[key] != null) {
    base = _pathCache[key]!;
  } else {
    base = fitPathToSize(_circleToCookie.toPath(progress: c), size);
    if (edge) _pathCache[key] = base;
  }
  if (turns == 0) return base;
  final cx = size.width / 2, cy = size.height / 2;
  final m = Matrix4.identity()
    ..translateByDouble(cx, cy, 0, 1)
    ..rotateZ(turns * 2 * math.pi)
    ..translateByDouble(-cx, -cy, 0, 1);
  return base.transform(m.storage);
}

/// Залитая форма кнопки с ребёнком (значком) по центру.
class CookieShape extends StatelessWidget {
  const CookieShape({
    super.key,
    required this.cookie,
    required this.color,
    this.turns = 0,
    this.size = 52,
    this.child,
  });

  final double cookie;
  final Color color;
  final double turns;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _CookiePainter(cookie, color, turns),
          child: Center(child: child),
        ),
      );
}

class _CookiePainter extends CustomPainter {
  const _CookiePainter(this.cookie, this.color, this.turns);

  final double cookie;
  final Color color;
  final double turns;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      cookiePath(size, cookie, turns),
      Paint()
        ..isAntiAlias = true
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_CookiePainter old) =>
      old.cookie != cookie || old.color != color || old.turns != turns;
}
