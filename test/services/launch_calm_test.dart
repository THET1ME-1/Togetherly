import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/launch_calm.dart';

void main() {
  Future<LaunchCalm> start(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: ListView(children: List.generate(60, (i) => SizedBox(height: 80, child: Text('$i'))))));
    final calm = LaunchCalm.forTest()
      ..clock = tester.binding.clock.stopwatch
      ..begin();
    return calm;
  }

  testWidgets('без запуска ожидания нет: фоновые входы идут сразу', (tester) async {
    var done = false;
    LaunchCalm.forTest().turn().then((_) => done = true);
    await tester.pump();
    expect(done, isTrue);
  });

  testWidgets('пока листают, тяжёлое ждёт, потом идёт по одному', (tester) async {
    final calm = await start(tester);
    calm.homeShown();
    final ran = <int>[];
    final at = <Duration>[];
    final clock = tester.binding.clock.stopwatch()..start();
    for (var i = 0; i < 3; i++) {
      calm.turn().then((_) {
        ran.add(i);
        at.add(clock.elapsed);
      });
    }
    // Восемь секунд листают без остановки.
    for (var s = 0; s < 8; s++) {
      await tester.drag(find.byType(ListView), const Offset(0, -60));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ran, isEmpty);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(ran, [0, 1, 2]);
    expect(at[1] - at[0], greaterThanOrEqualTo(LaunchCalm.gap));
    expect(at[2] - at[1], greaterThanOrEqualTo(LaunchCalm.gap));
    // Дальше ожидания нет.
    var late = false;
    calm.turn().then((_) => late = true);
    await tester.pump();
    expect(late, isTrue);
  });

  testWidgets('реклама ждёт не дольше своего предела', (tester) async {
    final calm = await start(tester);
    calm.homeShown();
    var ads = false;
    calm.turn(cap: const Duration(seconds: 6)).then((_) => ads = true);
    for (var s = 0; s < 5; s++) {
      await tester.drag(find.byType(ListView), const Offset(0, -60));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ads, isFalse);
    await tester.drag(find.byType(ListView), const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 1100));
    expect(ads, isTrue);
    await tester.pump(LaunchCalm.limit);
  });

  testWidgets('главная не показалась — очередь всё равно пойдёт', (tester) async {
    final calm = await start(tester);
    var done = false;
    calm.turn().then((_) => done = true);
    await tester.pump(LaunchCalm.limit);
    await tester.pump();
    expect(done, isTrue);
    await tester.pump(LaunchCalm.gap);
  });

  testWidgets('свернули — виджеты рабочего стола обновляются сразу', (tester) async {
    final calm = await start(tester);
    calm.homeShown();
    var done = false;
    calm.turn().then((_) => done = true);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(done, isTrue);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump(LaunchCalm.gap);
  });
}
