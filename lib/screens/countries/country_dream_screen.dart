import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../dict_strings.dart' show trKey;
import '../../services/map/country_shapes.dart';
import '../../theme/fonts.dart';
import '../../widgets/map/country_colors.dart';
import '../../widgets/map/country_panel.dart';

/// «Мечта сбылась»: сюда хотели оба и побывали вместе. Страна заливается от
/// середины, поднимается, на неё садится сердечко.
class CountryDreamScreen extends StatefulWidget {
  const CountryDreamScreen({super.key, required this.kit, required this.code, required this.theme});

  final CountryKit kit;
  final String code;
  final ThemeData theme;

  @override
  State<CountryDreamScreen> createState() => _CountryDreamScreenState();
}

class _CountryDreamScreenState extends State<CountryDreamScreen> with SingleTickerProviderStateMixin {
  static const _length = 3.4;
  late final _time = AnimationController(vsync: this, duration: Duration(milliseconds: (_length * 1000).round()));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_time.value > 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _time.value = 1;
    } else {
      _time.forward();
      HapticFeedback.mediumImpact();
    }
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.theme.colorScheme;
    final shape = widget.kit.shapes.byCode[widget.code]!;
    return Theme(
      data: widget.theme,
      child: Scaffold(
        key: const ValueKey('country-dream'),
        backgroundColor: cs.primary,
        body: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: _DreamPainter(shape, _time, cs.onPrimary, cs.primary)),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Spacer(flex: 13),
                    Expanded(
                      flex: 7,
                      child: FadeTransition(
                        opacity: CurvedAnimation(parent: _time, curve: const Interval(.3, .5, curve: Curves.easeOut)),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: SizedBox(
                                  width: MediaQuery.sizeOf(context).width - 56,
                                  child: Column(
                                    children: [
                                      Text(widget.kit.nameOf(widget.code),
                                          textAlign: TextAlign.center,
                                          style: AppFonts.unbounded(size: 30, weight: 700, height: 1.15, color: cs.onPrimary)),
                                      const SizedBox(height: 10),
                                      Text(trKey('wc.dream'),
                                          textAlign: TextAlign.center,
                                          style: AppFonts.onest(size: 18, weight: 700, color: cs.onPrimary)),
                                      const SizedBox(height: 6),
                                      Text(trKey('wc.dreamBody'),
                                          textAlign: TextAlign.center,
                                          style: AppFonts.onest(
                                              size: 16, weight: 500, height: 1.35, color: cs.onPrimary.withValues(alpha: .86))),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                    ),
                    FilledButton(
                      key: const ValueKey('country-dream-next'),
                      onPressed: () => Navigator.pop(context),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        shape: const StadiumBorder(),
                        backgroundColor: cs.onPrimary,
                        foregroundColor: cs.primary,
                        textStyle: AppFonts.onest(size: 16, weight: 700),
                      ),
                      child: Text(trKey('wc.next')),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DreamPainter extends CustomPainter {
  _DreamPainter(this.shape, this.time, this.paper, this.ground) : super(repaint: time);

  final CountryShape shape;
  final Animation<double> time;
  final Color paper;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value * _CountryDreamScreenState._length;
    double part(double from, double length) => ((t - from) / length).clamp(0.0, 1.0);
    final s = shape.silhouette;
    final fill = Curves.easeInOutCubic.transform(part(.35, .8));
    final up = Curves.easeOutCubic.transform(part(1.05, .8));
    final k = math.min(size.width * .62, size.height * .3) / 100;
    final middle = Offset(size.width / 2, size.height * .37);
    final lift = 20 * up;

    for (var i = 0; i < 3; i++) {
      final u = part(1.05 + i * .22, 1.7);
      if (u <= 0 || u >= 1) continue;
      canvas.drawCircle(
        middle,
        90 + Curves.easeOutCubic.transform(u) * size.width * .65,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - u) + .5
          ..color = paper.withValues(alpha: (1 - u) * (1 - u) * .7),
      );
    }

    void at(double dy, void Function() draw) {
      canvas.save();
      canvas.translate(middle.dx - s.size.width * k / 2, middle.dy - s.size.height * k / 2 + dy);
      canvas.scale(k);
      draw();
      canvas.restore();
    }

    at(0, () => canvas.drawPath(s.path, Paint()..color = paper.withValues(alpha: .22 * (1 - up))));
    if (up > 0) {
      final side = Paint()..color = Color.lerp(paper, ground, .32)!;
      for (var d = 0.0; d < lift; d += 1.2) {
        at(-d, () => canvas.drawPath(s.path, side));
      }
    }
    if (fill > 0) {
      at(-lift, () {
        canvas.clipPath(s.path);
        canvas.drawCircle(shape.pinInSilhouette, fill * 145, Paint()..color = paper);
      });
    }
    final heart = Curves.easeOutCubic.transform(part(1.5, .6));
    if (heart > 0) {
      at(-lift, () {
        canvas.translate(shape.pinInSilhouette.dx, shape.pinInSilhouette.dy);
        canvas.scale(1.7 * heart);
        canvas.drawPath(kCountryHeart, Paint()..color = ground);
      });
    }
  }

  @override
  bool shouldRepaint(_DreamPainter old) => old.shape != shape || old.paper != paper || old.ground != ground;
}
