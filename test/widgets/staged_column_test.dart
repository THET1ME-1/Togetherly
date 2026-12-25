import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/common/staged_column.dart';

void main() {
  testWidgets('сперва видимое, остальное по одному за кадр, верх не двигается', (tester) async {
    Widget page(int n) => MaterialApp(
          home: SingleChildScrollView(
            child: StagedColumn(
              first: 3,
              delay: const Duration(milliseconds: 300),
              children: [for (var i = 0; i < n; i++) SizedBox(height: 200, child: Text('$i'))],
            ),
          ),
        );
    await tester.pumpWidget(page(9));
    int count() => find.byType(Text, skipOffstage: false).evaluate().length;
    expect(count(), 3);
    await tester.pump(const Duration(milliseconds: 200));
    expect(count(), 3, reason: 'экран ещё едет');
    await tester.pump(const Duration(milliseconds: 110));
    var last = count();
    for (var f = 0; f < 12; f++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(count() - last, lessThanOrEqualTo(1));
      last = count();
      expect(tester.getTopLeft(find.text('0')).dy, 0);
    }
    expect(last, 9);
    // Собран — новые дети встают сразу.
    await tester.pumpWidget(page(12));
    await tester.pump();
    expect(count(), 12, reason: 'список дорос после загрузки — видно всё');
  });
}
