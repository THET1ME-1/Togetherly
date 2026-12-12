import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/widget_color.dart';
import 'package:love_app/widgets/widget_color_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Блок «Цвет виджетов» (12.12.2026).
void main() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFFD8413B));

  Future<List<Color?>> pump(WidgetTester t, double width, {double text = 1}) async {
    final picked = <Color?>[];
    await t.binding.setSurfaceSize(Size(width, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 700), textScaler: TextScaler.linear(text)),
        child: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: WidgetColorPicker(scheme: scheme, onChanged: picked.add),
          ),
        ),
      ),
    ));
    return picked;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await WidgetColor.instance.set(null);
  });

  testWidgets('нажатие на цвет и на «Как тема» отдаёт выбор', (t) async {
    final picked = await pump(t, 400);
    await t.tap(find.byKey(const Key('widget_color_#2F5FB3')));
    await t.tap(find.byKey(const Key('widget_color_theme')));
    expect(picked, [const Color(0xFF2F5FB3), null]);
  });

  for (final (w, scale) in [(320.0, 1.3), (360.0, 1.0), (412.0, 1.0)]) {
    testWidgets('ряды поровну, без переполнения — $w точек, шрифт $scale', (t) async {
      await pump(t, w, text: scale);
      expect(t.takeException(), isNull);
      final tops = <double>{};
      final perRow = <double, int>{};
      for (final e in find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('widget_color_')).evaluate()) {
        final y = t.getTopLeft(find.byWidget(e.widget)).dy;
        tops.add(y);
        perRow[y] = (perRow[y] ?? 0) + 1;
      }
      final counts = perRow.values.toList();
      expect(counts.reduce((a, b) => a > b ? a : b) - counts.reduce((a, b) => a < b ? a : b), lessThanOrEqualTo(1));
    });
  }
}
