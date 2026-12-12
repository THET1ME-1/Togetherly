import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/watch/watch_volume_sheet.dart';

/// Громкость видео отдельно от звонка в плеере своих роликов (отзыв
/// 06.12.2026). Тот же смысл, что у панели на странице комнаты: «Видео» по
/// квадрату, чтобы низ шкалы был мелким, «Голос» 0–200% и только в разговоре.
void main() {
  test('шкала видео по квадрату', () {
    expect(videoGainOf(100), 1.0);
    expect(videoGainOf(50), 0.25);
    expect(videoGainOf(10), closeTo(0.01, 1e-9));
    expect(videoGainOf(0), 0.0);
  });

  Future<void> pump(
    WidgetTester tester, {
    required bool live,
    ValueChanged<double>? onVideo,
    ValueChanged<double>? onVoice,
  }) async {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(1.3)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: WatchVolumePanel(
              videoLevel: 50,
              voiceLive: live,
              voiceVolume: 1.0,
              onVideo: onVideo ?? (_) {},
              onVoice: onVoice ?? (_) {},
            ),
          ),
        ),
      ),
    ));
  }

  testWidgets('без разговора — только видео', (tester) async {
    await pump(tester, live: false);
    expect(find.byKey(const ValueKey('watchVolumeVideo')), findsOneWidget);
    expect(find.byKey(const ValueKey('watchVolumeVoice')), findsNothing);
    expect(find.text('50%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('в разговоре — и голос, 320 точек, крупный шрифт', (tester) async {
    await pump(tester, live: true);
    expect(find.byKey(const ValueKey('watchVolumeVoice')), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ползунки отдают уровни', (tester) async {
    double? video;
    double? voice;
    await pump(tester, live: true, onVideo: (v) => video = v, onVoice: (v) => voice = v);
    await tester.drag(find.descendant(
      of: find.byKey(const ValueKey('watchVolumeVideo')),
      matching: find.byType(Slider),
    ), const Offset(-400, 0));
    expect(video, 0);
    await tester.drag(find.descendant(
      of: find.byKey(const ValueKey('watchVolumeVoice')),
      matching: find.byType(Slider),
    ), const Offset(400, 0));
    expect(voice, 2.0);
  });
}
