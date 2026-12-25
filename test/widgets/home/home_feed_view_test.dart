import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/home/home_block_slot.dart';
import 'package:love_app/widgets/home/home_feed_view.dart';

class _Born extends StatefulWidget {
  const _Born(this.log, this.i);
  final List<int> log;
  final int i;
  @override
  State<_Born> createState() => _BornState();
}

class _BornState extends State<_Born> {
  @override
  void initState() {
    super.initState();
    widget.log.add(widget.i);
  }

  @override
  Widget build(BuildContext context) => const SizedBox(height: 240);
}

void main() {
  testWidgets('блоки ниже экрана собираются сами, не больше одного-двух за кадр', (tester) async {
    final born = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: HomeFeedView(slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 900)),
        SliverList.builder(itemCount: 8, itemBuilder: (_, i) => HomeBlockSlot(child: _Born(born, i))),
      ]),
    ));
    expect(born.length, lessThan(3));
    for (var f = 0; f < 80; f++) {
      final before = born.length;
      await tester.pump(const Duration(milliseconds: 16));
      expect(born.length - before, lessThanOrEqualTo(2));
    }
    expect(born, [0, 1, 2, 3, 4, 5, 6, 7]);
    // Запас сжался: лишнего в раскладке нет, кадров никто не просит.
    expect(tester.widget<CustomScrollView>(find.byType(CustomScrollView)).cacheExtent, HomeFeedView.rest);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
