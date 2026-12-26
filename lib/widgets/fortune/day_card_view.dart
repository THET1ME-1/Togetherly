import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/day_card_widget.dart';

/// Виджет «Карта дня» таким, каким он встанет на рабочий стол. Рисует то же и
/// теми же числами, что `DayCardPainter.kt` и `DayCardWidget.swift`.
class DayCardView extends StatelessWidget {
  const DayCardView({super.key, required this.table, required this.back, required this.tuWow, required this.tuLook, this.card, this.face});

  final DayCardTable table;
  final DayCard? card;
  final ImageProvider? back, face, tuWow, tuLook;

  static ImageProvider? file(String path) => path.isNotEmpty && File(path).existsSync() ? FileImage(File(path)) : null;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final spec = DayCardSpec(box.biggest), open = card != null && face != null, s = spec.s;
      final at = spec.card(open: open), angle = spec.tilt(open: open) * math.pi / 180, text = spec.text(open: open);
      // Вшитые рубашка и Ту — пока не скачались выбранные парой.
      final picture = open ? face! : back ?? const AssetImage('assets/day_card/day_card_back.webp');
      final tu = (spec.wide ? tuWow : tuLook) ?? AssetImage('assets/day_card/day_card_tu_${spec.wide ? 'wow' : 'look'}.webp');
      return ClipRRect(
        borderRadius: BorderRadius.circular(28 * math.min(1, s)),
        child: Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: DayCardCloth(table, s))),
            Positioned.fromRect(
              rect: at.shift(Offset(6 * s, 7 * s)),
              child: Transform.rotate(
                angle: angle,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: const Color(0x5912060F), borderRadius: BorderRadius.circular(8 * s)),
                ),
              ),
            ),
            Positioned.fromRect(
              rect: at,
              child: Transform.rotate(
                angle: angle,
                child: Image(image: picture, fit: BoxFit.fill, gaplessPlayback: true),
              ),
            ),
            if (!open)
              Positioned.fromRect(
                rect: spec.tu,
                child: Image(image: tu, gaplessPlayback: true),
              ),
            if (spec.wide)
              Positioned.fromRect(
                rect: text,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: SizedBox(width: text.width, child: open ? _open(s) : _closed(s)),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _closed(double s) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        trKey('wlDcTitle'),
        style: TextStyle(
          fontFamily: 'Unbounded',
          fontWeight: FontWeight.w800,
          fontSize: 17 * s,
          height: 1.2,
          color: const Color(0xFFFFE9CC),
        ),
      ),
      SizedBox(height: 7 * s),
      Text(
        trKey('wlDcOne'),
        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5 * s, height: 1.3, color: const Color(0xFFFFE0C8)),
      ),
      SizedBox(height: 11 * s),
      DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xFFF0CF94), borderRadius: BorderRadius.circular(15 * s)),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14 * s, vertical: 7 * s),
          child: Text(
            trKey('wlDcOpen'),
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13 * s, height: 1.2, color: const Color(0xFF3A1320)),
          ),
        ),
      ),
    ],
  );

  Widget _open(double s) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        card!.line,
        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5 * s, height: 1.25, color: const Color(0xFFFFE9CC)),
      ),
      SizedBox(height: 7 * s),
      Text(
        card!.deed,
        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5 * s, height: 1.3, color: const Color(0xFFFFE0C8)),
      ),
    ],
  );
}

/// Сукно с двойной строчкой: пятна ткани, срезанные углы, звёзды или снежинки.
class DayCardCloth extends CustomPainter {
  const DayCardCloth(this.table, this.s);

  final DayCardTable table;
  final double s;

  /// Пятна в долях ширины и высоты, радиус в единицах; через одно светлое.
  static const spots = [
    (.12, .85, 30.0),
    (.38, .2, 24.0),
    (.55, .95, 34.0),
    (.72, .3, 28.0),
    (.86, .75, 38.0),
    (.97, .1, 22.0),
    (.03, .25, 26.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, fill = Paint()..isAntiAlias = true;
    canvas.drawRect(Offset.zero & size, fill..color = table.cloth);
    for (final (i, (x, y, r)) in spots.indexed) {
      fill.color = (i.isOdd ? table.light : table.dark).withValues(alpha: .5);
      canvas.drawOval(Rect.fromCenter(center: Offset(x * w, y * h), width: 2 * r * s, height: 1.6 * r * s), fill);
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..color = table.stitch;
    canvas.drawPath(frame(size, 9 * s, 13 * s), line..strokeWidth = 1.7 * s);
    canvas.drawPath(
      frame(size, 13.5 * s, 11 * s),
      line
        ..strokeWidth = .9 * s
        ..color = table.stitch.withValues(alpha: .7),
    );
    for (final c in [Offset(13 * s, 13 * s), Offset(w - 13 * s, 13 * s), Offset(13 * s, h - 13 * s), Offset(w - 13 * s, h - 13 * s)]) {
      if (table.snow) {
        line
          ..color = const Color(0xFFF7E7C4)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.5 * s;
        for (var i = 0; i < 3; i++) {
          final d = Offset(math.cos(i * math.pi / 3), math.sin(i * math.pi / 3)) * 5.5 * s;
          canvas.drawLine(c - d, c + d, line);
        }
      } else {
        final star = Path();
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4 - math.pi / 2, r = (i.isOdd ? 1.76 : 5.5) * s;
          final p = c + Offset(math.cos(a), math.sin(a)) * r;
          i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(star..close(), fill..color = table.stitch);
      }
    }
  }

  static Path frame(Size size, double d, double cut) {
    final w = size.width, h = size.height;
    return Path()
      ..moveTo(d + cut, d)
      ..lineTo(w - d - cut, d)
      ..lineTo(w - d, d + cut)
      ..lineTo(w - d, h - d - cut)
      ..lineTo(w - d - cut, h - d)
      ..lineTo(d + cut, h - d)
      ..lineTo(d, h - d - cut)
      ..lineTo(d, d + cut)
      ..close();
  }

  @override
  bool shouldRepaint(DayCardCloth old) => old.s != s || old.table.keys != table.keys;
}
