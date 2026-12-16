import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/chat/sticker_haptics.dart';
import 'package:love_app/widgets/chat/sticker_fx/sticker_fx.dart';

/// Эффект стикера Ту (16.12.2026): вибрация с силой, разбор sticker.json,
/// качание пузырей по дорожке страницы.
void main() {
  group('вибрация', () {
    test('щелчок — один короткий отрезок, тихий', () {
      final w = stickerWaveform([
        [0.1, 'tick', 0.3],
      ], 1);
      // Пауза до события и сам щелчок.
      expect(w.amps, [0, isPositive]);
      expect(w.timings.first, 100);
      expect(w.timings.last, 6);
      expect(w.amps.last, lessThan(130));
    });

    test('тяжёлый удар сильнее щелчка', () {
      final tick = stickerWaveform([
        [0, 'tick', 0.5],
      ], 1);
      final thud = stickerWaveform([
        [0, 'thud', 0.5],
      ], 1);
      expect(thud.amps.reduce((a, b) => a > b ? a : b), greaterThan(tick.amps.reduce((a, b) => a > b ? a : b)));
    });

    test('волна нарастает и уходит по силе, а не по длине импульса', () {
      final w = stickerWaveform([
        [0, 'swell', 1.0, 0.6],
      ], 1);
      final peak = w.amps.reduce((a, b) => a > b ? a : b);
      expect(w.amps.first, lessThan(peak));
      expect(w.amps.last, lessThan(peak));
      expect(w.timings.reduce((a, b) => a + b), lessThanOrEqualTo(620));
    });

    test('у каждого стикера одна и та же волна при каждом показе', () {
      final ev = [
        [0.2, 'purr', 0.4, 0.8],
        [1.0, 'patter', 0.5, 0.5, 14],
      ];
      expect(stickerWaveform(ev, 2).timings, stickerWaveform(ev, 2).timings);
    });

    test('мусор в дорожке не роняет', () {
      final w = stickerWaveform([
        'x',
        [],
        ['a', 'tick'],
        [0.1, 'неизвестно', 1],
      ], 1);
      expect(w.timings, isEmpty);
    });
  });

  test('sticker.json разбирается, дрожь — по кадрам', () {
    final m = StickerFxMeta.fromJson({
      'len': 3.2,
      'fps': 60,
      'sticker': [2, 10.5, 96],
      'screen': [
        [0, 0],
        [1.5, -2],
      ],
      'haptics': [
        [0, 'tick', 0.3],
      ],
    })!;
    expect(m.len, 3.2);
    expect(m.sticker, [2, 10.5, 96]);
    expect(m.screen[1], const Offset(1.5, -2));
    expect(StickerFxMeta.fromJson({'sticker': [1, 2]}), isNull);
  });

  testWidgets('пузырь в покое не обёрнут сдвигом', (tester) async {
    final c = StickerFxController(lang: 'ru');
    addTearDown(c.dispose);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: StickerFxSway(controller: c, messageId: 'm1', child: const SizedBox(width: 50, height: 20)),
    ));
    expect(find.byType(Transform), findsNothing);
    expect(c.swayOf('m1'), isNull);
  });
}
