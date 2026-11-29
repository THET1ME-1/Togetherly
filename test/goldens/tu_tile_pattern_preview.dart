import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/together/watch_pattern.dart';
import 'package:love_app/widgets/xmas/home_half_tile.dart';

/// Плитка Ту на главной с новогодним узором в углу (как у плиток экрана
/// «Смотрим») — на глаз. В общий прогон не входит:
/// `flutter test test/goldens/tu_tile_pattern_preview.dart`, снимки в
/// `build/tu-tile/`: `tile_<палитра>_<тема>_<число>.png` и `signs.png` —
/// все новогодние знаки крупно.
Future<void> _font(String family, String path) async {
  final loader = FontLoader(family)..addFont(Future.value(File(path).readAsBytesSync().buffer.asByteData()));
  await loader.load();
}

void main() {
  testWidgets('плитка Ту с новогодним узором', (tester) async {
    await _font('Onest', 'assets/fonts/Onest.ttf');
    await _font('Unbounded', 'assets/fonts/Unbounded.ttf');
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final dir = Directory('build/tu-tile')..createSync(recursive: true);

    Future<void> save(GlobalKey key, String name) async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final img = await b.toImage(pixelRatio: 3);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${dir.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    for (final (pal, name) in [(27, 'ny'), (0, 'pink')]) {
      for (final b in Brightness.values) {
        for (final seed in const ['mascot_1', 'mascot_2', 'mascot_3']) {
          final cs = ProfileTheme.themeFor(buildAppTheme(kPalettes[pal], b)).colorScheme;
          final key = GlobalKey();
          await tester.pumpWidget(MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ProfileTheme.themeFor(buildAppTheme(kPalettes[pal], b)),
            home: Scaffold(
              backgroundColor: cs.surface,
              body: Center(
                child: RepaintBoundary(
                  key: key,
                  child: Container(
                    color: cs.surface,
                    padding: const EdgeInsets.all(12),
                    child: SizedBox(
                      width: 171,
                      child: HomeHalfTile(
                        color: cs.secondaryContainer,
                        onTap: () {},
                        corner: WatchPattern(
                          motifs: WatchMotifs.newYear,
                          seed: watchPatternSeed(seed),
                          tones: watchPatternTones(cs.secondaryContainer),
                          cols: 2,
                          rows: 2,
                          cell: 36,
                        ),
                        top: Container(width: 48, height: 48, decoration: BoxDecoration(color: cs.primary.withValues(alpha: .5), shape: BoxShape.circle)),
                        bottom: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Ту', style: TextStyle(fontFamily: ProfileTheme.displayFont, fontWeight: FontWeight.w700, fontSize: 14, color: cs.onSecondaryContainer)),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                              decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(999)),
                              child: Text('Показать', style: TextStyle(fontSize: 12.5, color: cs.onPrimary, fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ));
          await tester.pump();
          await save(key, 'tile_${name}_${b.name}_$seed');
        }
      }
    }

    // раскладка плитки Ту в приложении — выбранная владельцем
    expect(
      [for (final c in watchPatternCells(WatchMotifs.newYear, kTuTilePatternSeed, 2, 2)) c.kind],
      ['gift', 'bauble', 'star', 'firtree'],
    );

    // все знаки крупно, по клетке 96 точек
    const kinds = ['gift', 'bauble', 'star', 'firtree', 'mitten', 'cane'];
    final key = GlobalKey();
    final tones = watchPatternTones(const Color(0xFFDCE3F2));
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: RepaintBoundary(
          key: key,
          child: CustomPaint(
            size: Size(96.0 * kinds.length, 96),
            painter: _Signs(kinds, tones),
          ),
        ),
      ),
    ));
    await tester.pump();
    await save(key, 'signs');
  });
}

class _Signs extends CustomPainter {
  _Signs(this.kinds, this.tones);
  final List<String> kinds;
  final List<Color> tones;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < kinds.length; i++) {
      canvas.save();
      canvas.translate(i * 96.0, 0);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 96, 96), Paint()..color = tones[i % 2 == 0 ? 1 : 3]);
      paintWatchMotif(canvas, kinds[i], 96, 0, tones[i % 2 == 0 ? 4 : 2], tones[i % 2 == 0 ? 1 : 3]);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Signs old) => false;
}
