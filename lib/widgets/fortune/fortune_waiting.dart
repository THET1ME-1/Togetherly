import 'package:flutter/material.dart';

import '../common/ambient_image.dart';

/// Комната гадания, пока страница готовится: тёмная, шар уже на своём месте.
/// Стол проявляется поверх, и шар остаётся там же.
class FortuneWaiting extends StatelessWidget {
  const FortuneWaiting({super.key, required this.ballUrl});

  final String ballUrl;

  /// Место шара на сцене страницы 390×844 (`game/bake_card.py`).
  static const _ball = Rect.fromLTWH(30, 212, 330, 330);

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF1B0712),
      child: LayoutBuilder(
        builder: (context, c) {
          final kx = c.maxWidth / 390, ky = c.maxHeight / 844;
          final side = _ball.width * kx;
          return Stack(
            children: [
              Positioned(
                left: _ball.left * kx,
                top: _ball.top * ky,
                width: side,
                height: side,
                child: AmbientNetworkImage(ballUrl, width: side, height: side),
              ),
            ],
          );
        },
      ),
    );
  }
}
