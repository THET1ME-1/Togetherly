import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/screens/memory_lane_screen.dart';
import 'package:love_app/widgets/unfold/photo_flight.dart';

/// 12.12.2026, владелец: «если открыть фото в полный экран из воспоминания,
/// то его нельзя масштабировать, как фото из чата». Щипок обязан увеличивать
/// кадр и в просмотре воспоминания — открытом тем же маршрутом, что из детали.
void main() {
  const one = GalleryItem(url: 'https://x.test/a.jpg', memoryId: 'm');
  const two = GalleryItem(url: 'https://x.test/b.jpg', memoryId: 'm');

  Future<void> open(WidgetTester t, {required bool route, bool single = false}) async {
    await t.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final gallery = FullscreenGallery(items: single ? const [one] : const [one, two], initialIndex: 0);
    if (!route) {
      await t.pumpWidget(MaterialApp(home: gallery));
    } else {
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(PhotoFlightRoute<void>(builder: (_) => gallery)),
                child: const Text('открыть'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('открыть'));
    }
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  double scale(WidgetTester t) {
    final v = t.widgetList<InteractiveViewer>(find.byType(InteractiveViewer)).first;
    return v.transformationController!.value.getMaxScaleOnAxis();
  }

  /// Щипок как на телефоне: первый палец успевает сдвинуться ([lead]) до того,
  /// как ляжет второй.
  Future<void> pinch(WidgetTester t, {Offset lead = Offset.zero}) async {
    final c = t.getCenter(find.byType(InteractiveViewer).first);
    final a = await t.startGesture(c - const Offset(0, 30), pointer: 11);
    for (var i = 0; i < 4; i++) {
      await a.moveBy(lead / 4);
      await t.pump(const Duration(milliseconds: 16));
    }
    final b = await t.startGesture(c + const Offset(0, 30), pointer: 12);
    for (var i = 0; i < 12; i++) {
      await a.moveBy(const Offset(0, -8));
      await b.moveBy(const Offset(0, 8));
      await t.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('щипок увеличивает кадр (маршрут полёта, как из детали)', (t) async {
    await open(t, route: true);
    expect(find.byType(InteractiveViewer), findsWidgets);
    await pinch(t);
    expect(scale(t), greaterThan(1.2));
  });

  testWidgets('щипок увеличивает кадр (обычный маршрут)', (t) async {
    await open(t, route: false);
    await pinch(t);
    expect(scale(t), greaterThan(1.2));
  });

  testWidgets('первый палец успел сдвинуться вниз — всё равно приближение', (t) async {
    await open(t, route: true);
    await pinch(t, lead: const Offset(0, 28));
    expect(scale(t), greaterThan(1.2));
  });

  // Кадр один (как у владельца, «1/1»): листать нечего, сдвиг вбок щипку не
  // мешает. Кадров несколько — сдвиг вбок до второго пальца забирает листание,
  // как и в просмотре чата.
  testWidgets('один кадр: первый палец успел сдвинуться вбок — всё равно приближение', (t) async {
    await open(t, route: true, single: true);
    await pinch(t, lead: const Offset(-28, 0));
    expect(scale(t), greaterThan(1.2));
  });
}
