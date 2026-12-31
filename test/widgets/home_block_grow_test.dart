import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/home/home_block_slot.dart';

/// Блок главной дорастает до полной высоты, как бы его ни дёргали: листали,
/// уходили со вкладки, меняли содержимое посреди роста. До 31.12.2026 плитка
/// «Ваш 2026» застревала обрезанной снизу в 8 случаях из 400.
void main() {
  testWidgets('рост блока не застревает за краем экрана', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var bad = 0;
    for (var seed = 0; seed < 400; seed++) {
      final r = Random(seed), h = ValueNotifier<double>(0), on = ValueNotifier(true), sc = ScrollController(), log = <String>[];
      await t.pumpWidget(MaterialApp(
        key: ValueKey(seed),
        home: ValueListenableBuilder(
          valueListenable: on,
          builder: (_, v, _) => TickerMode(
            enabled: v,
            child: CustomScrollView(controller: sc, slivers: [
              SliverReorderableList(itemCount: 6, onReorder: (_, _) {}, itemBuilder: (_, i) => GestureDetector(key: ValueKey(i), child: HomeBlockSlot(
                child: i != 1 ? const SizedBox(height: 500) : ValueListenableBuilder(valueListenable: h, builder: (_, v, _) => AnimatedSize(
                  duration: const Duration(milliseconds: 420), curve: Curves.easeInOutCubic, alignment: Alignment.topCenter,
                  child: SizedBox(key: const ValueKey('c'), width: double.infinity, height: v)))))),
            ]),
          ),
        ),
      ));
      for (var k = 0; k < 7; k++) {
        switch (r.nextInt(4)) {
          case 0: h.value = [0.0, 159.0, 167.0][r.nextInt(3)]; log.add('h${h.value}');
          case 1: on.value = !on.value; log.add('on${on.value}');
          case 2: sc.jumpTo([0.0, 200.0, 1800.0][r.nextInt(3)]); log.add('s${sc.offset}');
          case 3: log.add('-');
        }
        final ms = [0, 16, 100, 300][r.nextInt(4)];
        await t.pump(Duration(milliseconds: ms)); log.add('$ms');
      }
      on.value = true; h.value = 167; sc.jumpTo(100);
      await t.pump(); await t.pumpAndSettle();
      final box = t.renderObject<RenderBox>(find.byType(AnimatedSize, skipOffstage: false));
      if (box.size.height != 167) { if (bad++ < 4) debugPrint('$seed: ${box.size.height} $log'); }
    }
    expect(bad, 0);
  });
}
