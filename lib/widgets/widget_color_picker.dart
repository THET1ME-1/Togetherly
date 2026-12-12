import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import '../dict_strings.dart' show trKey;
import '../services/widget_color.dart';
import '../theme/fonts.dart';

/// Блок «Цвет виджетов» на экране виджетов (12.12.2026): «Как тема», готовые
/// цвета и «Любой цвет» — те же кружки, что у цвета комнатки «Чем заняты».
/// [onChanged] — выбор сохранён, виджеты пора перекрасить.
class WidgetColorPicker extends StatelessWidget {
  const WidgetColorPicker({super.key, required this.scheme, required this.onChanged});

  final ColorScheme scheme;
  final ValueChanged<Color?> onChanged;

  Future<void> _any(BuildContext context, Color? current) async {
    var chosen = current ?? kWidgetColors[3];
    final picked = await showDialog<Color>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(trKey('doing.roomAny')),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: chosen,
            onColorChanged: (c) => chosen = c,
            enableAlpha: false,
            labelTypes: const [],
            pickerAreaBorderRadius: BorderRadius.circular(16),
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.of(dialog).pop(chosen), child: Text(trKey('doing.done'))),
        ],
      ),
    );
    if (picked != null) onChanged(Color(0xFF000000 | (picked.toARGB32() & 0xFFFFFF)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = scheme;
    return ValueListenableBuilder<Color?>(
      valueListenable: WidgetColor.instance.color,
      builder: (context, current, _) {
        final custom = current != null && !kWidgetColors.contains(current);
        void pick(Color? c) {
          HapticFeedback.selectionClick();
          onChanged(c);
        }

        return Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(trKey('wcTitle'), style: AppFonts.onest(size: 16, weight: 700, color: cs.onSurface)),
            const SizedBox(height: 2),
            Text(trKey('wcHint'), style: AppFonts.onest(size: 13, weight: 500, color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            _rows([
              _swatch(cs,
                  key: 'theme',
                  color: cs.primary,
                  selected: current == null,
                  label: trKey('doing.roomTheme'),
                  icon: Icons.palette_rounded,
                  onTap: () => pick(null)),
              for (final c in kWidgetColors)
                _swatch(cs, key: _hex(c), color: c, selected: current == c, label: _hex(c), onTap: () => pick(c)),
              _swatch(cs,
                  key: 'any',
                  color: custom ? current : cs.surface,
                  selected: custom,
                  label: trKey('doing.roomAny'),
                  icon: custom ? null : Icons.add_rounded,
                  onTap: () => _any(context, current)),
            ]),
          ]),
        );
      },
    );
  }

  /// Кружки рядами поровну во всю ширину, как ряды кнопок Kadr: влезают все —
  /// один ряд, нет — ряды по ceil(n / рядов), без короткого хвоста.
  static Widget _rows(List<Widget> items) => LayoutBuilder(builder: (context, box) {
        const cell = 44.0;
        final fit = (box.maxWidth / cell).floor().clamp(1, items.length);
        final rows = (items.length / fit).ceil();
        final per = (items.length / rows).ceil();
        return Column(children: [
          for (var r = 0; r < rows; r++)
            Padding(
              padding: EdgeInsets.only(top: r == 0 ? 0 : 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = r * per; i < (r + 1) * per; i++)
                    i < items.length ? items[i] : const SizedBox(width: cell),
                ],
              ),
            ),
        ]);
      });

  static String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  Widget _swatch(ColorScheme cs,
      {required String key,
      required Color color,
      required bool selected,
      required String label,
      required VoidCallback onTap,
      IconData? icon}) {
    final ink = color.computeLuminance() > 0.5 ? const Color(0xFF4B2A31) : Colors.white;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkResponse(
        key: Key('widget_color_$key'),
        onTap: onTap,
        radius: 24,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: selected ? cs.primary : Colors.transparent, width: 2.5),
          ),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: cs.outlineVariant, width: 1.5),
            ),
            child: icon == null ? null : Icon(icon, size: 18, color: ink),
          ),
        ),
      ),
    );
  }
}
