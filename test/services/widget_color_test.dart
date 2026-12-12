import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/widget_color.dart';
import 'package:love_app/services/widget_theme_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Цвет всех виджетов (12.12.2026): «Как тема» или выбранный цвет.
void main() {
  final base = ColorScheme.fromSeed(seedColor: const Color(0xFFD8413B));

  test('цвет не выбран — палитра темы как есть', () {
    expect(WidgetColor.schemeOf(null, base), same(base));
  });

  test('выбран синий — заливка виджета синяя, надпись белая, яркость темы', () {
    const blue = Color(0xFF2F5FB3);
    final s = WidgetColor.schemeOf(blue, base);
    expect(s.primary, blue);
    expect(s.onPrimary, Colors.white);
    expect(s.brightness, base.brightness);
    expect(WidgetThemeSync.rolesOf(s)['primary'], blue);
  });

  test('белый — надпись тёмная, заливка остаётся белой', () {
    final s = WidgetColor.schemeOf(const Color(0xFFFFFFFF), base);
    expect(s.onPrimary.computeLuminance(), lessThan(.1));
    expect(WidgetThemeSync.rolesOf(s)['primary'], const Color(0xFFFFFFFF));
  });

  test('выбор сохраняется между запусками, «Как тема» его стирает', () async {
    SharedPreferences.setMockInitialValues({});
    await WidgetColor.instance.set(const Color(0xFF2E9E7A));
    WidgetColor.instance.color.value = null;
    await WidgetColor.instance.load();
    expect(WidgetColor.instance.color.value, const Color(0xFF2E9E7A));
    await WidgetColor.instance.set(null);
    await WidgetColor.instance.load();
    expect(WidgetColor.instance.color.value, isNull);
  });
}
