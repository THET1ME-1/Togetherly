import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/common/guide_mascot.dart';

/// Ту пропал с главной (29.11.2026, сборка с телефона владельца): в журнале
/// `Could not getPixels for frame 1` — распаковщик анимации споткнулся на
/// кадре, картинка ушла в ошибку и показывала пустой квадрат. Кэш картинок
/// держал сломанную загрузку, и Ту оставался пустым до перезапуска
/// приложения, даже если сбой был разовым. Картинка обязана загрузиться
/// заново сама.

/// Первая загрузка отдаёт кадр и падает на следующем, вторая — целая.
class _FlakyAnim extends ImageProvider<_FlakyAnim> {
  _FlakyAnim(this.frame);
  final ui.Image frame;
  int loads = 0;

  @override
  Future<_FlakyAnim> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_FlakyAnim key, ImageDecoderCallback decode) {
    loads++;
    final c = _Manual();
    final broken = loads == 1;
    scheduleMicrotask(() {
      c.show(ImageInfo(image: frame.clone()));
      if (broken) c.fail(Exception('Could not getPixels for frame 1'));
    });
    return c;
  }
}

class _Manual extends ImageStreamCompleter {
  void show(ImageInfo info) => setImage(info);
  void fail(Object e) => reportError(exception: e, silent: true);
}

void main() {
  testWidgets('кадр не распаковался — Ту загружается заново, а не остаётся пустым', (tester) async {
    final frame = await tester.runAsync(() async {
      final r = ui.PictureRecorder();
      ui.Canvas(r).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = const Color(0xFFFF0000));
      return r.endRecording().toImage(4, 4);
    });
    final provider = _FlakyAnim(frame!);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: HealingArtImage(provider: provider, side: 40, retryAfter: const Duration(milliseconds: 300))),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.byType(RawImage), findsNothing, reason: 'после сбоя — пустое место');

    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    await tester.pump();
    expect(provider.loads, 2, reason: 'сломанная загрузка выброшена из кэша и сделана заново');
    final shown = tester.widget<RawImage>(find.byType(RawImage));
    expect(shown.image, isNotNull);
    imageCache.clear();
  });

  testWidgets('без повторов картинка остаётся пустой — так было у Ту', (tester) async {
    final frame = await tester.runAsync(() async {
      final r = ui.PictureRecorder();
      ui.Canvas(r).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = const Color(0xFFFF0000));
      return r.endRecording().toImage(4, 4);
    });
    final provider = _FlakyAnim(frame!);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: HealingArtImage(provider: provider, side: 40, maxRetries: 0)),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(provider.loads, 1);
    expect(find.byType(RawImage), findsNothing);
    imageCache.clear();
  });
}
