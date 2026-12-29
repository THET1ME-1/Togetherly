import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Тушь прилавка: ею обведено всё нарисованное, ею же пишем.
const Color kFairInk = Color(0xFF2A0C18);

/// Слово на вывеске: золотые буквы в туши по дуге доски. На рисунке слова нет,
/// чтобы вывеска говорила на языке приложения.
class FairSign extends StatelessWidget {
  const FairSign(this.word, {super.key});

  final String word;

  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(182, 34), painter: _SignPainter(word.toUpperCase()));
}

class _SignPainter extends CustomPainter {
  _SignPainter(this.word);

  final String word;

  TextPainter _letter(String c, double size, {Color? fill, double stroke = 0}) => TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: c,
      style: TextStyle(
        fontFamily: 'Unbounded',
        fontSize: size,
        fontWeight: FontWeight.w800,
        height: 1,
        color: stroke == 0 ? fill : null,
        foreground: stroke == 0
            ? null
            : (Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = stroke
                ..strokeJoin = StrokeJoin.round
                ..color = kFairInk),
      ),
    ),
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final chars = word.characters.toList();
    const gap = 5.4;
    var fs = 19.5;
    double measure(double f) => chars.fold<double>(-gap, (t, c) => t + _letter(c, f, fill: kFairInk).width + gap);
    final w0 = measure(fs);
    if (w0 > size.width) fs *= size.width / w0;
    final total = measure(fs);
    var x = (size.width - total) / 2;
    for (final c in chars) {
      final w = _letter(c, fs, fill: kFairInk).width;
      // Доска выгнута: к краям буквы опускаются и чуть наклоняются.
      final u = (x + w / 2 - size.width / 2) / 24.6;
      canvas
        ..save()
        ..translate(x + w / 2, size.height / 2 - 1 + u * u * .28)
        ..rotate(u * 1.1 * math.pi / 180);
      void put(TextPainter p, double dy) => p.paint(canvas, Offset(-p.width / 2, dy - p.height / 2));
      put(_letter(c, fs, stroke: 5.4), 1.8);
      put(_letter(c, fs, stroke: 4), 0);
      put(_letter(c, fs, fill: const Color(0xFFE3AB48)), 0);
      put(_letter(c, fs, fill: const Color(0xFFFFEDBD)), -.7);
      canvas.restore();
      x += w + gap;
    }
  }

  @override
  bool shouldRepaint(_SignPainter old) => old.word != word;
}

/// Снегопад над прилавком: 34 снежинки, как в макете.
class FairSnow extends CustomPainter {
  FairSnow(this.time) : super(repaint: time);

  /// Секунды от начала.
  final ValueNotifier<double> time;

  static double _hash(int i) {
    final v = math.sin(i * 127.1 + 311.7) * 43758.5453;
    return v - v.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rim = Paint()..color = const Color(0x802A0C18), snow = Paint()..color = const Color(0xFFF6F9FF);
    final t = time.value;
    for (var i = 0; i < 34; i++) {
      final r = 1.2 + (i % 5) * .62, v = .022 + (i % 5) * .010;
      final fall = _hash(i + 50) + t * v, lap = fall.floor();
      final x = (_hash(i + lap * 34) + math.sin(_hash(i + 90) * 6 + t * .7) * .012) * size.width;
      final p = Offset(x, (fall - lap) * (size.height + 12) - 6);
      canvas
        ..drawCircle(p, r + 1, rim)
        ..drawCircle(p, r, snow);
    }
  }

  @override
  bool shouldRepaint(FairSnow old) => old.time != time;
}

/// Лучи за выигрышем.
class FairRays extends CustomPainter {
  const FairRays();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2;
    final paint = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0x33FFDF7A), Color(0x33FFDF7A), Color(0x00FFDF7A)],
        stops: [0, .2, .62],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    final path = Path();
    for (var i = 0; i < 15; i++) {
      path
        ..moveTo(c.dx, c.dy)
        ..arcTo(Rect.fromCircle(center: c, radius: r), i * math.pi * 2 / 15, math.pi / 15, false)
        ..close();
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(FairRays old) => false;
}
