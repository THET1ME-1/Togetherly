import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/common/ambient_clock.dart';
import 'package:love_app/widgets/common/ambient_image.dart';

/// Анимированные картинки каталога меняют кадры от общих часов
/// (29.11.2026): верх главной шёл около 100 кадров в секунду при
/// неподвижном экране — каждая анимированная картинка Flutter (котики
/// настроения, рамка аватарки, Ту) держала свой таймер, и кадры экрана
/// шли вразнобой. Здесь кадры меняются только на тиках общих часов.
void main() {
  late Uint8List anim;
  setUpAll(() => anim = File('test/fixtures/chest_frames_3.webp').readAsBytesSync());
  tearDown(() {
    imageCache.clear();
    AmbientClock.debugReset();
  });

  Future<Uint8List> load(String _) async => anim;

  testWidgets('кадры меняются, и только на тиках общих часов', (tester) async {
    final changes = <Duration>[];
    final provider = AmbientImageProvider('test://a', loader: load);
    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((_, _) => changes.add(tester.binding.clock.now().difference(DateTime(2000)) ));
    stream.addListener(listener);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    final ticksBefore = AmbientClock.debugTicks.length;
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(changes.length, greaterThan(3), reason: 'анимация идёт: ${changes.length} кадров');
    expect(AmbientClock.debugTicks.length, greaterThan(ticksBefore), reason: 'кадры меняют общие часы');
    stream.removeListener(listener);
    expect(AmbientClock.debugRunning, isFalse, reason: 'картинку не показывают — часы стоят');
  });

  testWidgets('две картинки меняют кадры в одни и те же тики', (tester) async {
    final a = <int>[], b = <int>[];
    final sa = AmbientImageProvider('test://a', loader: load).resolve(ImageConfiguration.empty);
    final sb = AmbientImageProvider('test://b', loader: load).resolve(ImageConfiguration.empty);
    final la = ImageStreamListener((_, _) => a.add(AmbientClock.debugTicks.length));
    final lb = ImageStreamListener((_, _) => b.add(AmbientClock.debugTicks.length));
    sa.addListener(la);
    sb.addListener(lb);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    // Номер тика на каждой смене кадра (без первого кадра — он по загрузке).
    final ta = a.skip(1).toSet(), tb = b.skip(1).toSet();
    expect(ta, isNotEmpty);
    expect(tb.difference(ta.union({...ta.map((t) => t + 1), ...ta.map((t) => t - 1)})), isEmpty,
        reason: 'вторая картинка меняет кадры на своих моментах: $ta / $tb');
    sa.removeListener(la);
    sb.removeListener(lb);
  });

  testWidgets('виджет показывает картинку', (tester) async {
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: Image(image: AmbientImageProvider('test://w', loader: load), width: 40, height: 40),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });
}
