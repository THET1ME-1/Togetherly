import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Иней на плитке «Ёлка» главной — вариант «А. Иней» макета
/// https://claude.ai/artifact/BNbP3oj7rYSXAWAfiRS3h9 (выбран владельцем
/// 28.11.2026).
///
/// Снежинки в тон надписей плитки вокруг ёлки, крупная уходит за верхний
/// правый угол, рядом искры. Числа сняты с макета, где плитка 171×116. Ёлка
/// стоит у правого края, поэтому узор держится правого края, а по высоте —
/// верха. Снежинка или искра, задевающая надпись, не рисуется.
///
/// В кадр иней идёт готовой картинкой: на главной всё время что-то движется
/// (ёлка качается, Ту дышит), а Impeller на Android растр векторной записи
/// не держит — без картинки 270 штрихов растрировались бы в каждом кадре.

/// Ширина плитки в макете: на ней узор стоит ровно как нарисован.
const double kXtFrostMockWidth = 171;

/// Три тона инея: крупная снежинка, заметные и бледные.
enum XtFrostTone { big, strong, soft }

class XtFrostFlake {
  const XtFrostFlake(this.center, this.radius, this.rotation, this.tone);

  final Offset center;
  final double radius;

  /// Поворот в градусах.
  final double rotation;
  final XtFrostTone tone;
}

class XtFrostDot {
  const XtFrostDot(this.center, this.radius);

  final Offset center;
  final double radius;
}

class XtFrostLayout {
  const XtFrostLayout(this.flakes, this.dots);

  final List<XtFrostFlake> flakes;
  final List<XtFrostDot> dots;
}

// Снежинки макета: x, y, радиус, поворот, тон.
const _flakes = <(double, double, double, double, XtFrostTone)>[
  (160, 4, 40, 8, XtFrostTone.big),
  (98, 20, 7, 10, XtFrostTone.strong),
  (128, 38, 5, 30, XtFrostTone.strong),
  (156, 54, 6, 0, XtFrostTone.strong),
  (88, 52, 4.5, 20, XtFrostTone.strong),
  (116, 9, 3.5, 40, XtFrostTone.soft),
  (148, 86, 4.5, 15, XtFrostTone.soft),
  (104, 80, 3.5, 0, XtFrostTone.soft),
  (72, 30, 3, 25, XtFrostTone.soft),
];

// Искры макета: x, y, радиус.
const _dots = <(double, double, double)>[(110, 30, 1.1), (140, 20, 0.9), (82, 70, 1), (160, 72, 0.9), (124, 60, 0.8)];

/// Сколько воздуха оставить между инеем и надписью.
const double _air = 2;

bool _touches(Offset c, double r, Rect rect) {
  final nearest = Offset(c.dx.clamp(rect.left, rect.right), c.dy.clamp(rect.top, rect.bottom));
  return (nearest - c).distance < r + _air;
}

/// Узор на плитке ширины [width] без снежинок и искр, задевающих места
/// надписей [keepOut] (в точках плитки).
XtFrostLayout xtFrostLayout(double width, List<Rect> keepOut) {
  final shift = width - kXtFrostMockWidth;
  bool free(Offset c, double r) => !keepOut.any((k) => _touches(c, r, k));
  final flakes = <XtFrostFlake>[
    for (final (x, y, r, rot, tone) in _flakes)
      if (free(Offset(x + shift, y), r)) XtFrostFlake(Offset(x + shift, y), r, rot, tone),
  ];
  final dots = <XtFrostDot>[
    for (final (x, y, r) in _dots)
      if (free(Offset(x + shift, y), r)) XtFrostDot(Offset(x + shift, y), r),
  ];
  return XtFrostLayout(flakes, dots);
}

// Снежинка: шесть лучей, на каждом две пары веточек под 45°.
void _addFlake(Path path, XtFrostFlake f) {
  final c = f.center, r = f.radius;
  for (var k = 0; k < 6; k++) {
    final a = (f.rotation + k * 60) * math.pi / 180;
    final ray = Offset(math.sin(a), -math.cos(a));
    path
      ..moveTo(c.dx, c.dy)
      ..lineTo(c.dx + ray.dx * r, c.dy + ray.dy * r);
    for (final (along, length) in const [(0.62, 0.3), (0.34, 0.18)]) {
      final base = c + ray * (r * along);
      for (final side in const [-1, 1]) {
        final b = a + side * math.pi / 4;
        path
          ..moveTo(base.dx, base.dy)
          ..lineTo(base.dx + math.sin(b) * r * length, base.dy - math.cos(b) * r * length);
      }
    }
  }
}

/// Прозрачность и толщина штриха тона — как в макете, в тёмной теме чуть
/// плотнее: на тёмной плитке тот же иней иначе пропадает.
({double alpha, double width}) _stroke(XtFrostTone tone, bool dark) => switch (tone) {
  XtFrostTone.big => (alpha: dark ? 0.13 : 0.1, width: 1.6),
  XtFrostTone.strong => (alpha: dark ? 0.34 : 0.26, width: 1.35),
  XtFrostTone.soft => (alpha: dark ? 0.24 : 0.18, width: 1.0),
};

/// Нарисовать иней вектором цветом надписей [color]. Каждый тон — одним
/// контуром: лучи из одного центра не густеют на пересечении, как в SVG.
void xtPaintFrost(Canvas canvas, XtFrostLayout layout, {required Color color, required bool dark}) {
  // порядок слоёв макета: бледные, заметные, крупная, искры
  for (final tone in const [XtFrostTone.soft, XtFrostTone.strong, XtFrostTone.big]) {
    final path = Path();
    for (final f in layout.flakes) {
      if (f.tone == tone) _addFlake(path, f);
    }
    final s = _stroke(tone, dark);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s.width
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: s.alpha),
    );
  }
  if (layout.dots.isEmpty) return;
  final dots = Path();
  for (final d in layout.dots) {
    dots.addOval(Rect.fromCircle(center: d.center, radius: d.radius));
  }
  // на светлой плитке искры белые, на тёмной — цветом надписей
  canvas.drawPath(dots, Paint()..color = dark ? color.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.9));
}

/// Иней во всю плитку: растрируется один раз на размер, цвета и места
/// надписей, дальше в кадр идёт готовая картинка.
class XtTileFrost extends StatefulWidget {
  const XtTileFrost({super.key, required this.color, required this.dark, required this.keepOut});

  /// Цвет надписей плитки.
  final Color color;

  /// Плитка тёмная.
  final bool dark;

  /// Места надписей в точках плитки: иней их обходит.
  final List<Rect> keepOut;

  /// Сколько раз иней растрировался (для теста).
  static int debugRasterBuilds = 0;

  @override
  State<XtTileFrost> createState() => _XtTileFrostState();
}

class _XtTileFrostState extends State<XtTileFrost> {
  ui.Image? _image;
  String _imageKey = '';

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  ui.Image _raster(Size size, double dpr) {
    final rects = widget.keepOut.map((r) => '${r.left},${r.top},${r.right},${r.bottom}').join(';');
    final key = '${size.width}x${size.height}@$dpr|${widget.color.toARGB32()}|${widget.dark}|$rects';
    final ready = _image;
    if (ready != null && key == _imageKey) return ready;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(dpr);
    xtPaintFrost(canvas, xtFrostLayout(size.width, widget.keepOut), color: widget.color, dark: widget.dark);
    final picture = rec.endRecording();
    final image = picture.toImageSync(math.max(1, (size.width * dpr).ceil()), math.max(1, (size.height * dpr).ceil()));
    picture.dispose();
    _image?.dispose();
    _image = image;
    _imageKey = key;
    XtTileFrost.debugRasterBuilds++;
    return image;
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // своя граница: качание ёлки не перезаписывает слой инея
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          if (!size.isFinite || size.isEmpty) return const SizedBox.shrink();
          return CustomPaint(size: size, painter: _FrostImagePainter(_raster(size, dpr), dpr));
        },
      ),
    );
  }
}

class _FrostImagePainter extends CustomPainter {
  _FrostImagePainter(this.image, this.dpr);

  final ui.Image image;
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    // точка картинки — точка экрана: без растяжения
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(0, 0, image.width / dpr, image.height / dpr),
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_FrostImagePainter old) => old.image != image || old.dpr != dpr;
}
