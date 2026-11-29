import 'package:flutter/material.dart';

/// Половина блока маскота на главной (декабрь): плитка высотой [height],
/// картинка сверху, внизу название и одна строка. Низ ужимается (`FittedBox`),
/// а не вылезает: при крупном шрифте телефона и пилюле «Вернуть» в 92 точки
/// содержимого иначе не помещалось.
class HomeHalfTile extends StatefulWidget {
  const HomeHalfTile({
    super.key,
    required this.color,
    required this.top,
    required this.bottom,
    required this.onTap,
    this.height = 116,
    this.corner,
  });

  final Color color;
  final Widget top;
  final Widget bottom;
  final VoidCallback onTap;
  final double height;

  /// Узор в правом верхнем углу, квадрат 72 со скруглённым нижним левым
  /// углом — как у плитки «Играть вместе» экрана «Смотрим».
  final Widget? corner;

  @override
  State<HomeHalfTile> createState() => _HomeHalfTileState();
}

class _HomeHalfTileState extends State<HomeHalfTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 80),
        curve: Curves.easeOut,
        child: Container(
          height: widget.height,
          clipBehavior: widget.corner == null ? Clip.none : Clip.antiAlias,
          decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(24)),
          child: Stack(
            children: [
              if (widget.corner != null)
                Positioned(
                  top: 0,
                  right: 0,
                  width: 72,
                  height: 72,
                  child: IgnorePointer(
                    child: ClipRRect(
                      borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(24)),
                      child: widget.corner,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(
                  builder: (context, c) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      widget.top,
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.bottomLeft,
                            child: SizedBox(width: c.maxWidth, child: widget.bottom),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
