import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../unfold/unfold_touch.dart';

/// Обложка записи 18+ под размытием с замком; касание её раскрывает.
///
/// Касание ловится, только пока замок висит. Раскрытая обложка касаний не
/// берёт: их получает то, что вокруг, и открывает видео или снимок. Раньше
/// второе касание закрывало замок обратно, и видео 18+ на странице записи не
/// открывалось никак (обращение Леси, 15.12.2026).
class BlurAfterTap extends StatefulWidget {
  final Widget child;
  const BlurAfterTap({super.key, required this.child});

  @override
  State<BlurAfterTap> createState() => _BlurAfterTapState();
}

class _BlurAfterTapState extends State<BlurAfterTap> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _revealed ? null : () => setState(() => _revealed = true),
      // RepaintBoundary isolates the expensive BackdropFilter GPU pass so it
      // doesn't invalidate the surrounding layout on every frame.
      child: RepaintBoundary(
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            // Пока обложка под размытием, в полёт к просмотру она не идёт:
            // сама картинка под ним чистая.
            UnfoldVeiled(veiled: !_revealed, child: widget.child),
            if (!_revealed)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.lock_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
