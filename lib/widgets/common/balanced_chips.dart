import 'package:flutter/material.dart';

import 'fit_text.dart';

/// Ряд кнопок-чипов по правилу Kadr (узкие телефоны, 03.12.2026):
///
/// * каждая строка во всю ширину, кнопки делят её по длине своих подписей —
///   короткая не забирает у длинной, правого рваного края нет;
/// * на узком экране или с крупным шрифтом подпись сперва ужимается до
///   [minScale] кегля ([FitText]), дальше кнопки встают в строки;
/// * строк столько, сколько нужно, и кнопки делятся между ними поровну
///   (5 → 3 + 2), а не «сколько влезло и одна в хвосте».
///
/// [chip] получает готовую подпись (ужимается сама) и кладёт её в кнопку;
/// [extra] — ширина кнопки сверх текста подписи: поля, значок, зазоры.
class BalancedChips extends StatelessWidget {
  const BalancedChips({
    super.key,
    required this.count,
    required this.label,
    required this.chip,
    this.extra,
    this.style,
    this.spacing = 8,
    this.runSpacing = 8,
    this.minScale = .85,
  });

  final int count;
  final String Function(int i) label;
  final Widget Function(int i, Widget label) chip;
  final double Function(int i)? extra;
  final TextStyle? style;
  final double spacing;
  final double runSpacing;
  final double minScale;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    final base = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(builder: (context, box) {
      final text = [for (var i = 0; i < count; i++) textWidth(label(i), base, scaler: scaler, direction: direction)];
      final pad = [for (var i = 0; i < count; i++) extra?.call(i) ?? 0];
      final rows = balancedRows(
        text: text,
        extra: pad,
        width: box.maxWidth,
        spacing: spacing,
        minScale: minScale,
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) SizedBox(height: runSpacing),
            Row(children: [
              for (var k = 0; k < rows[r].length; k++) ...[
                if (k > 0) SizedBox(width: spacing),
                Expanded(
                  // Доля строки — обычная ширина кнопки, в сотых точки.
                  flex: ((text[rows[r][k]] + pad[rows[r][k]]) * 100).round().clamp(1, 1 << 30),
                  child: chip(
                    rows[r][k],
                    FitText(label(rows[r][k]), style: style, minScale: minScale),
                  ),
                ),
              ],
            ]),
          ],
        ],
      );
    });
  }
}

/// Раскладка по строкам: номера кнопок каждой строки. Строк — наименьшее
/// число, при котором в каждой строке подписи влезают хотя бы ужатыми до
/// [minScale]; кнопки делятся между строками поровну, первые строки берут
/// лишнюю. Ширина кнопки в строке — доля по обычной ширине (`text + extra`).
List<List<int>> balancedRows({
  required List<double> text,
  required List<double> extra,
  required double width,
  double spacing = 8,
  double minScale = .85,
}) {
  final n = text.length;
  List<List<int>> split(int rows) {
    final out = <List<int>>[];
    var at = 0;
    for (var r = 0; r < rows; r++) {
      final size = n ~/ rows + (r < n % rows ? 1 : 0);
      out.add([for (var i = at; i < at + size; i++) i]);
      at += size;
    }
    return out;
  }

  bool fits(List<int> row) {
    final room = width - spacing * (row.length - 1);
    final total = row.fold<double>(0, (a, i) => a + text[i] + extra[i]);
    if (total <= 0) return true;
    for (final i in row) {
      final allot = room * (text[i] + extra[i]) / total;
      // Запас в точку: дробная ширина иногда округляется вверх.
      if (allot - extra[i] - 1 < text[i] * minScale) return false;
    }
    return true;
  }

  for (var rows = 1; rows < n; rows++) {
    final plan = split(rows);
    if (plan.every(fits)) return plan;
  }
  return split(n);
}
