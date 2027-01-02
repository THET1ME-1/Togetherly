import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show Distance, LatLng;

import '../../models/pair_point.dart';

/// Наши точки на карте (TOG-7, макет «Наши точки»): булавка-капля с
/// значком, остриём в точке, и зона пунктирным кругом.

/// Цвет точки по значку, как в макете: дом — цвет темы, учёба — зелёный,
/// работа — синий, спортзал — янтарный, своё — цвет темы.
Color pointTone(String icon, ColorScheme cs) => switch (icon) {
      'school' => const Color(0xFF3F7D5C),
      'work' => const Color(0xFF2E4A78),
      'fitness_center' => const Color(0xFF8A5A12),
      _ => cs.primary,
    };

/// Булавка-капля: квадрат со скруглением 50% и острым углом внизу, повёрнут
/// на 45°. Остриё — нижняя середина виджета.
class PointPin extends StatelessWidget {
  const PointPin({super.key, required this.icon, required this.color, required this.ring, this.size = 48});

  final IconData icon;
  final Color color;
  final Color ring;
  final double size;

  /// Высота виджета: капля, повёрнутая на 45°, плюс остриё.
  static double heightFor(double size) => size * (0.5 + math.sqrt2 / 2);

  @override
  Widget build(BuildContext context) {
    final r = size / 2;
    return SizedBox(
      width: size,
      height: heightFor(size),
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
        Positioned(
          top: 0,
          child: Transform.rotate(
            angle: -math.pi / 4,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: color,
                border: Border.all(color: ring, width: 3),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(r),
                  topRight: Radius.circular(r),
                  bottomRight: Radius.circular(r),
                  bottomLeft: const Radius.circular(6),
                ),
              ),
              child: Transform.rotate(
                angle: math.pi / 4,
                child: Icon(icon, size: size * .46, color: Colors.white),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Зона точки на карте: круг пунктиром в метрах, как в макете.
class PointZone {
  const PointZone(this.at, this.meters, this.color);
  final LatLng at;
  final double meters;
  final Color color;
}

/// Слой flutter_map: зоны точек пунктирными кругами (в CircleLayer
/// flutter_map 8 пунктира нет).
class PointZoneLayer extends StatelessWidget {
  const PointZoneLayer({super.key, required this.zones, this.fill = .10, this.stroke = .55});

  final List<PointZone> zones;
  final double fill;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return MobileLayerTransformer(
      child: IgnorePointer(
        child: CustomPaint(
          size: camera.size,
          painter: _ZonePainter(camera, zones, fill, stroke),
        ),
      ),
    );
  }
}

class _ZonePainter extends CustomPainter {
  _ZonePainter(this.camera, this.zones, this.fill, this.stroke);

  final MapCamera camera;
  final List<PointZone> zones;
  final double fill;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    for (final z in zones) {
      final c = camera.getOffsetFromOrigin(z.at);
      final edge = camera.getOffsetFromOrigin(const Distance().offset(z.at, z.meters, 0));
      final r = (edge - c).distance;
      if (r < 2) continue;
      canvas.drawCircle(c, r, Paint()..color = z.color.withValues(alpha: fill));
      _dashedCircle(canvas, c, r - 1, Paint()
        ..color = z.color.withValues(alpha: stroke)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
    }
  }

  /// Пунктир 6 через 5 точек, число штрихов — по длине круга.
  static void _dashedCircle(Canvas canvas, Offset c, double r, Paint paint) {
    final n = math.max(8, (2 * math.pi * r / 11).round());
    final step = 2 * math.pi / n;
    final dash = step * 6 / 11;
    final rect = Rect.fromCircle(center: c, radius: r);
    for (var i = 0; i < n; i++) {
      canvas.drawArc(rect, i * step, dash, false, paint);
    }
  }

  @override
  bool shouldRepaint(_ZonePainter old) =>
      old.camera != camera || old.zones != zones || old.fill != fill || old.stroke != stroke;
}

/// Обычная ширина булавки точки; свой размер — умножить на [PairPoint.pinScale].
const double kPointPinSize = 44;

/// Булавка точки пары с её цветом и размером.
Widget pairPointPin(PairPoint p, ColorScheme cs) => PointPin(
    icon: pointGlyph(p.icon), color: pointTone(p.icon, cs), ring: Colors.white, size: kPointPinSize * p.pinScale);
