import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/pair_countries.dart';
import '../../services/map/country_shapes.dart';
import 'country_colors.dart';

/// Силуэт страны кусочком пазла — вместо флага: тот же цвет и та же
/// толщина, что на глобусе.
class CountryPiece extends StatelessWidget {
  const CountryPiece({super.key, required this.shape, required this.kind, required this.colors, required this.size});

  final CountryShape shape;
  final CountryKind kind;
  final CountryColors colors;

  /// Наибольшее место; силуэт вписывается целиком.
  final Size size;

  /// Ширина рисунка при высоте [height], не шире [maxWidth].
  static double widthFor(CountryShape s, double height, double maxWidth) {
    final z = s.silhouette.size;
    return math.min(maxWidth, height * z.width / z.height).clamp(18.0, maxWidth);
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: size,
        painter: _PiecePainter(shape, kind, colors, Theme.of(context).colorScheme.outlineVariant),
      );
}

class _PiecePainter extends CustomPainter {
  _PiecePainter(this.shape, this.kind, this.colors, this.empty);

  final CountryShape shape;
  final CountryKind kind;
  final CountryColors colors;
  final Color empty;

  @override
  void paint(Canvas canvas, Size size) {
    final s = shape.silhouette;
    final deep = kind.visited ? math.min(6.0, size.shortestSide * .09) : 0.0;
    const pad = 2.0;
    final k = math.min((size.width - pad * 2) / s.size.width, (size.height - pad * 2 - deep) / s.size.height);
    canvas.translate((size.width - s.size.width * k) / 2, (size.height - deep - s.size.height * k) / 2);
    Paint line(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w / k
      ..strokeJoin = StrokeJoin.round
      ..color = c;
    canvas.scale(k);
    if (!kind.visited) {
      canvas.drawPath(s.path, Paint()..color = kind.wanted ? colors.want : empty);
      if (kind == CountryKind.wantBoth) {
        final at = shape.pinInSilhouette;
        canvas.translate(at.dx, at.dy);
        canvas.scale(1.15 / k);
        canvas.drawPath(kCountryHeart, Paint()..color = colors.together);
      }
      return;
    }
    final side = Paint()..color = colors.sideOf(kind);
    for (var d = deep; d > 0; d -= 1) {
      canvas.save();
      canvas.translate(0, d / k);
      canvas.drawPath(s.path, side);
      canvas.drawPath(s.path, line(colors.sideOf(kind), .8));
      canvas.restore();
    }
    final top = Paint();
    if (kind == CountryKind.apart) {
      top.shader = colors.stripes(Offset.zero, 7 / k);
    } else {
      top.color = colors.of(kind);
    }
    canvas.drawPath(s.path, top);
    canvas.drawPath(s.path, line(colors.edge, .8));
  }

  @override
  bool shouldRepaint(_PiecePainter old) => old.shape != shape || old.kind != kind || old.colors != colors || old.empty != empty;
}
