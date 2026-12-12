import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/common/balanced_chips.dart';

/// Ряд кнопок по правилу Kadr: каждая строка во всю ширину, кнопки делят её
/// по длине подписей; не влезает — строки делятся поровну, а не «четыре и
/// одна в хвосте».
void main() {
  const labels = ['Дом', 'Работа', 'Учёба', 'Спортзал', 'Своё'];

  Future<List<Rect>> lay(WidgetTester t, double width, {double scale = 1, List<String> items = labels}) async {
    t.view.physicalSize = Size(width, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: BalancedChips(
                count: items.length,
                label: (i) => items[i],
                chip: (i, label) => Container(
                  key: ValueKey('c$i'),
                  height: 40,
                  color: Colors.red,
                  child: Center(child: label),
                ),
                extra: (_) => 34,
              ),
            ),
          ),
        ),
      ),
    ));
    return [for (var i = 0; i < items.length; i++) t.getRect(find.byKey(ValueKey('c$i')))];
  }

  // Строки, как они легли: группы по верхнему краю.
  List<List<Rect>> rows(List<Rect> rects) {
    final out = <double, List<Rect>>{};
    for (final r in rects) {
      out.putIfAbsent(r.top, () => []).add(r);
    }
    return out.values.toList();
  }

  testWidgets('широко — одна строка во всю ширину', (t) async {
    final r = await lay(t, 900);
    expect(rows(r), hasLength(1));
    expect(r.first.left, 0);
    expect(r.last.right, closeTo(900, .5));
  });

  testWidgets('узко — строки поровну (3 + 2), каждая во всю ширину', (t) async {
    final r = await lay(t, 320, scale: 1.3);
    final rr = rows(r);
    expect(rr.length, greaterThan(1));
    final counts = [for (final row in rr) row.length];
    expect(counts.reduce((a, b) => a > b ? a : b) - counts.reduce((a, b) => a < b ? a : b), lessThanOrEqualTo(1));
    for (final row in rr) {
      expect(row.first.left, 0);
      expect(row.last.right, closeTo(320, .5));
    }
  });

  testWidgets('ширина делится по длине подписей: «Спортзал» шире «Дом»', (t) async {
    final r = await lay(t, 900);
    expect(r[3].width, greaterThan(r[0].width));
  });

  testWidgets('320 точек, шрифт 1,3 — без переполнений', (t) async {
    await lay(t, 320, scale: 1.3, items: const ['Очень длинное название точки', 'Дом', 'Отметить точку']);
    expect(t.takeException(), isNull);
  });
}
