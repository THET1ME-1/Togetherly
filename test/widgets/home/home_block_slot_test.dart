import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/hint_queue.dart';
import 'package:love_app/widgets/home/home_block_slot.dart';

/// Блок главной, который узнаёт свою высоту не сразу: карта ждёт настройки,
/// гадание — сохранённое состояние стола. До этого он пустой.
class _LateBlock extends StatefulWidget {
  const _LateBlock(this.name, this.height);
  final String name;
  final double height;
  static final Map<String, int> births = {};

  @override
  State<_LateBlock> createState() => _LateBlockState();
}

class _LateBlockState extends State<_LateBlock> with SingleTickerProviderStateMixin {
  bool _ready = false;
  late final AnimationController idle =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  static final Map<String, _LateBlockState> alive = {};

  @override
  void initState() {
    super.initState();
    alive[widget.name] = this;
    _LateBlock.births.update(widget.name, (n) => n + 1, ifAbsent: () => 1);
    Timer(const Duration(milliseconds: 40), () {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    idle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: _ready ? widget.height : 0, child: Text(widget.name));
}

const _blocks = {'сундук': 150.0, 'маскоты': 100.0, 'карта': 280.0, 'задания': 230.0, 'желания': 170.0, 'лента': 1600.0};

Widget _home({required bool slots}) => MaterialApp(
      home: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 700, child: Text('таймер'))),
          SliverReorderableList(
            itemCount: _blocks.length,
            onReorder: (_, _) {},
            itemBuilder: (_, i) {
              final e = _blocks.entries.elementAt(i);
              final child = _LateBlock(e.key, e.value);
              return KeyedSubtree(key: ValueKey(e.key), child: slots ? HomeBlockSlot(child: child) : child);
            },
          ),
        ],
      ),
    );

/// Ведёт палец по 12 точек за кадр и возвращает самый большой скачок ленты
/// сверх хода пальца.
Future<double> _drag(WidgetTester tester, double total) async {
  double worst = 0;
  final g = await tester.startGesture(const Offset(400, 300));
  final step = total.sign * 12;
  for (double d = 0; d.abs() < total.abs(); d += step) {
    final before = {for (final n in _blocks.keys) n: _top(tester, n)};
    final from = _pos(tester).pixels;
    await g.moveBy(Offset(0, step));
    await tester.pump(const Duration(milliseconds: 16));
    // Лента прыгает и так, что общих блоков до и после кадра не остаётся.
    final slid = (_pos(tester).pixels - from + step).abs();
    if (slid > worst) worst = slid;
    for (final n in _blocks.keys) {
      final a = before[n], b = _top(tester, n);
      if (a == null || b == null) continue;
      final extra = (b - a - step).abs();
      if (extra > worst) worst = extra;
    }
  }
  await g.up();
  await tester.pump(const Duration(milliseconds: 500));
  return worst;
}

/// Верх блока на экране. Блоки за экраном поиск не отдаёт.
double? _top(WidgetTester tester, String name) {
  final f = find.text(name);
  return f.evaluate().isEmpty ? null : tester.getTopLeft(f).dy;
}

ScrollPosition _pos(WidgetTester tester) => tester.state<ScrollableState>(find.byType(Scrollable).first).position;

Future<double> _downAndUp(WidgetTester tester, {required bool slots}) async {
  _LateBlock.births.clear();
  await tester.pumpWidget(_home(slots: slots));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  await _drag(tester, -2000);
  expect(_pos(tester).pixels, greaterThan(1500));
  final worst = await _drag(tester, 1900);
  return worst;
}

void main() {
  testWidgets('без ячейки лента прыгает при листании вверх (как было)', (tester) async {
    final worst = await _downAndUp(tester, slots: false);
    expect(worst, greaterThan(50));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('с ячейкой лента идёт за пальцем, блоки не рождаются заново', (tester) async {
    final worst = await _downAndUp(tester, slots: true);
    expect(_LateBlock.births, {for (final n in _blocks.keys) n: 1});
    // Трение отпускания и порог касания — единицы точек.
    expect(worst, lessThan(20));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('за экраном анимации блока стоят, на экране идут', (tester) async {
    await tester.pumpWidget(_home(slots: true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    // Доехали до карты: сундук рядом.
    await _drag(tester, -500);
    final chest = _LateBlockState.alive['сундук']!;
    expect(chest.idle.isAnimating && TickerMode.valuesOf(chest.context).enabled, isTrue);
    await _drag(tester, -1700);
    await tester.pump(const Duration(milliseconds: 16));
    expect(TickerMode.valuesOf(chest.context).enabled, isFalse);
    await _drag(tester, 2100);
    await tester.pump(const Duration(milliseconds: 16));
    expect(TickerMode.valuesOf(chest.context).enabled, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('подсказка не цепляется за блок, который за экраном', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      home: ListView(children: [
        HomeBlockSlot(child: SizedBox(key: key, height: 200)),
        for (var i = 0; i < 20; i++) const SizedBox(height: 300),
      ]),
    ));
    expect(hintTargetLaid(key), isTrue);
    tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(3000);
    await tester.pump();
    await tester.pump();
    expect(key.currentContext, isNotNull);
    expect(hintTargetLaid(key), isFalse);
  });
}
