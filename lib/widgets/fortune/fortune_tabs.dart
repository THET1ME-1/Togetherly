import 'package:flutter/material.dart';

/// «Сундук | Гадание» вместо заголовка экрана сундука. Точка на «Гадании» —
/// партнёр вытянул карту и ждёт вторую. Размеры и ход — как у того же
/// переключателя на странице гадания: при переходе один сменяет другой.
class FortuneTabs extends StatelessWidget {
  const FortuneTabs({
    super.key,
    required this.chest,
    required this.fortune,
    required this.telling,
    required this.dot,
    required this.onFortune,
    this.onFortuneDown,
  });

  final String chest;
  final String fortune;

  /// Подвижная часть уже уехала на «Гадание»: страница догружается.
  final bool telling;
  final bool dot;
  final VoidCallback onFortune;
  final VoidCallback? onFortuneDown;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget label(String text, bool on) => Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 300),
              style: TextStyle(
                fontFamily: 'Onest',
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1,
                color: on ? cs.onInverseSurface : cs.onSurface,
              ),
              child: Text(text, maxLines: 1),
            ),
          ),
        );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 232),
      child: Container(
        height: 46,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(23)),
        child: Stack(
          children: [
            AnimatedAlign(
              duration: const Duration(milliseconds: 450),
              curve: const Cubic(.3, 0, .1, 1),
              alignment: telling ? Alignment.centerRight : Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: .5,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: cs.inverseSurface, borderRadius: BorderRadius.circular(19)),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(child: Semantics(selected: !telling, button: true, child: label(chest, !telling))),
                Expanded(
                  child: Semantics(
                    selected: telling,
                    button: true,
                    child: GestureDetector(
                      key: const ValueKey('fortune-tab'),
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (_) => onFortuneDown?.call(),
                      onTap: onFortune,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          label(fortune, telling),
                          Positioned(
                            right: 9,
                            top: 4,
                            child: AnimatedScale(
                              duration: const Duration(milliseconds: 350),
                              curve: Curves.easeOutCubic,
                              scale: dot && !telling ? 1 : 0,
                              child: const SizedBox.square(
                                dimension: 9,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(color: Color(0xFFE8505B), shape: BoxShape.circle),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
