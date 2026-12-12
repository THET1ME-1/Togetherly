import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Текст, который на узком экране уменьшает кегль, а не режется.
///
/// Одна строка ([maxLines] = 1): кегль уменьшается, пока строка не влезет в
/// ширину, но не ниже [minScale]; дальше обычное многоточие.
///
/// Несколько строк: кегль уменьшается, пока в ширину не влезет самое длинное
/// слово. Без этого Flutter рвёт длинное слово посреди («Improvizat / ory»),
/// потому что переносов по слогам у него нет.
///
/// Мерит с учётом системного масштаба шрифта, поэтому на «крупном шрифте»
/// работает так же, как на обычном.
class FitText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int maxLines;
  final double minScale;
  final TextAlign? textAlign;

  const FitText(
    this.text, {
    super.key,
    this.style,
    this.maxLines = 1,
    this.minScale = 0.6,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final factor = constraints.hasBoundedWidth
            ? fitFactor(
                text,
                base,
                constraints.maxWidth,
                scaler: scaler,
                direction: direction,
                singleLine: maxLines == 1,
                minScale: minScale,
              )
            : 1.0;
        final size = base.fontSize ?? 14;
        return Text(
          text,
          style: factor < 1 ? base.copyWith(fontSize: size * factor) : base,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
        );
      },
    );
  }
}

/// Ширина [text] в одну строку при стиле [style] и масштабе шрифта [scaler].
double textWidth(
  String text,
  TextStyle style, {
  TextScaler scaler = TextScaler.noScaling,
  TextDirection direction = TextDirection.ltr,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: direction,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final w = painter.width;
  painter.dispose();
  return w;
}

/// Во сколько раз уменьшить кегль [style], чтобы [text] влез в [maxWidth]:
/// целиком в одну строку ([singleLine]) или хотя бы самым длинным словом.
/// 1 — уменьшать не надо; не меньше [minScale].
double fitFactor(
  String text,
  TextStyle style,
  double maxWidth, {
  TextScaler scaler = TextScaler.noScaling,
  TextDirection direction = TextDirection.ltr,
  bool singleLine = true,
  double minScale = 0.7,
}) {
  if (text.isEmpty || maxWidth <= 0 || maxWidth.isInfinite) return 1;
  final size = style.fontSize ?? 14;
  double widthOf(String s, double factor) => textWidth(
    s,
    factor == 1 ? style : style.copyWith(fontSize: size * factor),
    scaler: scaler,
    direction: direction,
  );

  // Что должно влезть: вся строка или самое широкое слово.
  var target = text;
  var needed = widthOf(text, 1);
  if (!singleLine) {
    needed = 0;
    for (final word in text.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      final w = widthOf(word, 1);
      if (w > needed) {
        needed = w;
        target = word;
      }
    }
  }
  // Небольшой запас: ширина с дробной частью иногда округляется вверх.
  final room = maxWidth - 1;
  if (needed <= room) return 1;
  // Разрядка букв из темы с кеглем не уменьшается, поэтому одной пропорции
  // мало: перемеряем и дожимаем, пока слово не влезет.
  var factor = room / needed;
  for (var i = 0; i < 4 && factor > minScale; i++) {
    final w = widthOf(target, factor);
    if (w <= room) break;
    factor *= room / w;
  }
  return math.max(minScale, factor);
}
