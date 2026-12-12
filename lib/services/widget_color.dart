import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/profile_theme.dart';

/// Готовые цвета виджетов. Насыщеннее пастели комнаток «Чем заняты»: на них
/// ложится крупная заливка («755 дней вместе»), а не только стена.
const List<Color> kWidgetColors = [
  Color(0xFFD8413B), // красный
  Color(0xFFE8557A), // розовый
  Color(0xFF8B5CF6), // сиреневый
  Color(0xFF2F5FB3), // синий
  Color(0xFF2E9E7A), // зелёный
  Color(0xFFF08C2A), // оранжевый
  Color(0xFF26262B), // графит
  Color(0xFFFFFFFF), // белый
];

/// Цвет всех виджетов рабочего стола (12.12.2026, просьба: «сделать
/// возможность изменять цвет виджета… как в виджете действия Ту, цвет для
/// всех виджетов»). null — как тема приложения (по умолчанию).
///
/// Виджеты Android и iPhone берут палитру из одного места — `WidgetThemeSync`
/// (ключи `wtheme_*`): подмена схемы там перекрашивает их все. Выбор живёт на
/// этом телефоне: виджеты стоят на его рабочем столе.
class WidgetColor {
  WidgetColor._();
  static final WidgetColor instance = WidgetColor._();

  static const String _key = 'widget_color_v1';

  /// Выбранный цвет; null — как тема.
  final ValueNotifier<Color?> color = ValueNotifier<Color?>(null);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getInt(_key);
      color.value = v == null ? null : Color(v);
    } catch (_) {}
  }

  Future<void> set(Color? c) async {
    color.value = c;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (c == null) {
        await prefs.remove(_key);
      } else {
        await prefs.setInt(_key, c.toARGB32() | 0xFF000000);
      }
    } catch (_) {}
  }

  /// Схема виджетов: [base] (тема приложения) или схема выбранного цвета той же
  /// яркости. Заливкой (`primary`) встаёт ровно выбранный цвет, надпись на нём —
  /// белая или тёмная по контрасту; контейнеры и остальное — его тональное
  /// семейство.
  ColorScheme apply(ColorScheme base) => schemeOf(color.value, base);

  static ColorScheme schemeOf(Color? chosen, ColorScheme base) {
    if (chosen == null) return base;
    final c = Color(chosen.toARGB32() | 0xFF000000);
    final on = c.computeLuminance() > 0.45 ? const Color(0xFF22191B) : Colors.white;
    return ProfileTheme.schemeOf(c, base.brightness).copyWith(primary: c, onPrimary: on);
  }
}
