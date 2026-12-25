import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/common/late_build.dart';

void main() {
  Widget page(int n, {bool when = true, String tail = ''}) => MaterialApp(
        home: SingleChildScrollView(
          child: Column(children: [
            for (var i = 0; i < n; i++) LateBuild(when: when, builder: (_) => SizedBox(height: 90, child: Text('$i$tail'))),
          ]),
        ),
      );
  int count() => find.byType(Text, skipOffstage: false).evaluate().length;

  testWidgets('части встают по одной за кадр, сверху вниз', (tester) async {
    await tester.pumpWidget(page(5));
    expect(count(), 0);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      expect(count(), i + 1);
      expect(find.text('$i', skipOffstage: false), findsOneWidget);
    }
    // Дальше это обычный виджет: новое значение видно сразу.
    await tester.pumpWidget(page(5, tail: '!'));
    expect(find.text('4!', skipOffstage: false), findsOneWidget);
  });

  testWidgets('when: false — сразу, revealAll — всё разом, ушедшие не мешают', (tester) async {
    await tester.pumpWidget(page(4, when: false));
    expect(count(), 4);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(6));
    await tester.pump();
    LateBuild.revealAll();
    await tester.pump();
    expect(count(), 6);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(6));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(2));
    await tester.pump();
    await tester.pump();
    expect(count(), 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ленивый список не собирает лишнего, пока карточки ждут', (tester) async {
    final built = <int>{};
    await tester.pumpWidget(MaterialApp(
      home: ListView.builder(
        itemCount: 100,
        itemBuilder: (_, i) => LateBuild(hold: 420, builder: (_) {
          built.add(i);
          return SizedBox(height: 420, child: Text('$i'));
        }),
      ),
    ));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(built.length, lessThan(6));
  });
}
