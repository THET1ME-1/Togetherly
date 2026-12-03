import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/chest/chest_frames.dart';

/// Сундук без анимаций (системное «убрать анимации» или переключатель
/// «Анимации» в настройках): покой стоит одним кадром, открытие сразу
/// кончается — на слабом телефоне анимация тянулась до 30 с (03.12.2026).
void main() {
  final bytes = File('test/fixtures/anim_curtain_10x50ms.webp').readAsBytesSync();

  Widget still(Widget child) => MaterialApp(
        builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: w!),
        home: Center(child: child),
      );

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 70));
    }
  }

  testWidgets('покой стоит одним кадром', (t) async {
    ChestFrames.debugPut('s://idle', bytes);
    final frames = <int>[];
    await t.pumpWidget(still(ChestFrames(url: 's://idle', still: null, side: 100, onFrame: frames.add)));
    await settle(t);
    expect(find.byType(RawImage), findsOneWidget, reason: 'кадр на месте');
    expect(frames.length, lessThanOrEqualTo(1), reason: 'кадры не идут: $frames');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('открытие кончается сразу и встаёт открытым сундуком', (t) async {
    ChestFrames.debugPut('s://open', bytes);
    ChestFrames.debugPut('s://hold', bytes);
    final frames = <int>[];
    var done = 0;
    await t.pumpWidget(still(ChestFrames(
      url: 's://open',
      still: null,
      side: 100,
      loop: false,
      afterUrl: 's://hold',
      onFrame: frames.add,
      onDone: () => done++,
    )));
    await settle(t);
    expect(done, 1);
    expect(frames, isEmpty, reason: 'открытие не проигрывается');
    expect(find.byType(RawImage), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
