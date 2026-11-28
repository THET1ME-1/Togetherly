import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/xmas_tree.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/xmas_tree_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/xmas/tile_frost.dart';
import 'package:love_app/widgets/xmas/tree_home_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Иней на плитке «Ёлка» (вариант «А. Иней» макета
/// https://claude.ai/artifact/BNbP3oj7rYSXAWAfiRS3h9, 28.11.2026).

// Снежинки и искры макета: плитка 171×116, координаты SVG как есть.
const _mockFlakes = [
  (x: 160.0, y: 4.0, r: 40.0, rot: 8.0, tone: XtFrostTone.big),
  (x: 98.0, y: 20.0, r: 7.0, rot: 10.0, tone: XtFrostTone.strong),
  (x: 128.0, y: 38.0, r: 5.0, rot: 30.0, tone: XtFrostTone.strong),
  (x: 156.0, y: 54.0, r: 6.0, rot: 0.0, tone: XtFrostTone.strong),
  (x: 88.0, y: 52.0, r: 4.5, rot: 20.0, tone: XtFrostTone.strong),
  (x: 116.0, y: 9.0, r: 3.5, rot: 40.0, tone: XtFrostTone.soft),
  (x: 148.0, y: 86.0, r: 4.5, rot: 15.0, tone: XtFrostTone.soft),
  (x: 104.0, y: 80.0, r: 3.5, rot: 0.0, tone: XtFrostTone.soft),
  (x: 72.0, y: 30.0, r: 3.0, rot: 25.0, tone: XtFrostTone.soft),
];
const _mockDots = [
  (x: 110.0, y: 30.0, r: 1.1),
  (x: 140.0, y: 20.0, r: 0.9),
  (x: 82.0, y: 70.0, r: 1.0),
  (x: 160.0, y: 72.0, r: 0.9),
  (x: 124.0, y: 60.0, r: 0.8),
];

bool _circleHitsRect(Offset c, double r, Rect rect) {
  final nx = c.dx.clamp(rect.left, rect.right);
  final ny = c.dy.clamp(rect.top, rect.bottom);
  return (Offset(nx, ny) - c).distance < r;
}

void main() {
  group('узор', () {
    test('на ширине макета снежинки и искры стоят там же, где в макете', () {
      final l = xtFrostLayout(171, const []);
      expect(l.flakes.map((f) => (x: f.center.dx, y: f.center.dy, r: f.radius, rot: f.rotation, tone: f.tone)).toList(), _mockFlakes);
      expect(l.dots.map((d) => (x: d.center.dx, y: d.center.dy, r: d.radius)).toList(), _mockDots);
    });

    test('узор держится правого края, как ёлка', () {
      final l = xtFrostLayout(151, const []);
      for (var i = 0; i < _mockFlakes.length; i++) {
        expect(l.flakes[i].center, Offset(_mockFlakes[i].x - 20, _mockFlakes[i].y));
      }
      for (var i = 0; i < _mockDots.length; i++) {
        expect(l.dots[i].center, Offset(_mockDots[i].x - 20, _mockDots[i].y));
      }
    });

    test('снежинка, задевающая надпись, пропадает, остальные на месте', () {
      // надпись под маленькой снежинкой (72, 30)
      final l = xtFrostLayout(171, const [Rect.fromLTWH(12, 26, 58, 10)]);
      expect(l.flakes.length, _mockFlakes.length - 1);
      expect(l.flakes.any((f) => f.center == const Offset(72, 30)), isFalse);
      expect(l.dots.length, _mockDots.length);
    });
  });

  group('плитка', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await LocaleService.instance.setLanguage(AppLanguage.ru);
    });

    Future<void> pumpTile(
      WidgetTester tester, {
      required double phone,
      required double scale,
      required List<TreeToy> toys,
      bool fresh = false,
      Brightness br = Brightness.light,
    }) async {
      // без отметки просмотра все игрушки партнёра — новые («Имя +N»)
      XmasTreeService.instance.debugSet(
        group: 'g',
        season: 2026,
        me: 'me',
        state: TreeState(toys: toys),
        seenAt: fresh ? null : DateTime(2100),
      );
      await tester.binding.setSurfaceSize(Size(phone, 300));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = ProfileTheme.themeFor(buildAppTheme(kPalettes[0], br));
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: MediaQuery(
            data: MediaQueryData(size: Size(phone, 300), textScaler: TextScaler.linear(scale), devicePixelRatio: 3),
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    const Expanded(child: SizedBox(height: 116)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TreeHomeTile(groupId: 'g', season: 2026, myUid: 'me', partnerName: 'Александра-Валентина Константиновна', onOpen: () {}),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    const two = [TreeToy(id: '1', toy: 'red', x: 50, y: 60, author: 'him'), TreeToy(id: '2', toy: 'red', x: 40, y: 50, author: 'me')];

    for (final phone in [320.0, 360.0, 412.0]) {
      for (final scale in [1.0, 1.3]) {
        for (final (name, toys, fresh) in [('2 игрушки', two, false), ('пустая', const <TreeToy>[], false), ('партнёр +1', two, true)]) {
          testWidgets('$name, экран $phone, шрифт ×$scale: снежинки не заходят на надписи', (tester) async {
            await pumpTile(tester, phone: phone, scale: scale, toys: toys, fresh: fresh);
            expect(tester.takeException(), isNull);
            final tile = find.byType(TreeHomeTile);
            final origin = tester.getTopLeft(tile);
            final width = tester.getSize(tile).width;
            final frost = tester.widget<XtTileFrost>(find.byType(XtTileFrost));
            final layout = xtFrostLayout(width, frost.keepOut);
            final texts = find.descendant(of: tile, matching: find.byType(RichText));
            expect(texts, findsWidgets);
            for (final e in texts.evaluate()) {
              final box = e.renderObject! as RenderBox;
              // низ плитки сжимает FittedBox: прямоугольник — с учётом сжатия
              final rect = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size).shift(-origin);
              // каждая надпись лежит внутри одного из запретных мест узора
              expect(
                frost.keepOut.any((k) => k.inflate(0.5).contains(rect.topLeft) && k.inflate(0.5).contains(rect.bottomRight)),
                isTrue,
                reason: 'надпись $rect вне ${frost.keepOut}',
              );
              for (final f in layout.flakes) {
                expect(_circleHitsRect(f.center, f.radius, rect), isFalse, reason: 'снежинка ${f.center} на надписи $rect');
              }
              for (final d in layout.dots) {
                expect(_circleHitsRect(d.center, d.radius, rect), isFalse, reason: 'искра ${d.center} на надписи $rect');
              }
            }
            // у пустой ёлки круглая «+» внизу — тоже запретное место
            if (toys.isEmpty) {
              final plus = find.descendant(of: tile, matching: find.byIcon(Icons.add_rounded));
              final r = (tester.getTopLeft(plus) - origin) & tester.getSize(plus);
              expect(frost.keepOut.any((k) => k.inflate(0.5).contains(r.topLeft) && k.inflate(0.5).contains(r.bottomRight)), isTrue);
            }
          });
        }
      }
    }

    testWidgets('иней тёмный в тёмной теме и светлый в светлой', (tester) async {
      await pumpTile(tester, phone: 390, scale: 1, toys: two);
      expect(tester.widget<XtTileFrost>(find.byType(XtTileFrost)).dark, isFalse);
      await pumpTile(tester, phone: 390, scale: 1, toys: two, br: Brightness.dark);
      expect(tester.widget<XtTileFrost>(find.byType(XtTileFrost)).dark, isTrue);
    });

    testWidgets('иней рисуется картинкой один раз, хоть ёлка и качается', (tester) async {
      XtTileFrost.debugRasterBuilds = 0;
      await pumpTile(tester, phone: 390, scale: 1, toys: two);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(XtTileFrost.debugRasterBuilds, 1);
    });
  });

  testWidgets('картинка инея совпадает с вектором до точки', (tester) async {
    const size = Size(171, 116);
    const fg = Color(0xFF5C421A);
    final key = GlobalKey();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(devicePixelRatio: 3),
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: SizedBox.fromSize(
              size: size,
              child: const XtTileFrost(color: fg, dark: false, keepOut: []),
            ),
          ),
        ),
      ),
    );
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final got = await tester.runAsync(() async {
      final img = await boundary.toImage(pixelRatio: 3);
      return (await img.toByteData())!.buffer.asUint8List();
    });
    final want = await tester.runAsync(() async {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec)..scale(3);
      xtPaintFrost(c, xtFrostLayout(size.width, const []), color: fg, dark: false);
      final img = await rec.endRecording().toImage(513, 348);
      return (await img.toByteData())!.buffer.asUint8List();
    });
    expect(got!.length, want!.length);
    var sum = 0;
    for (var i = 0; i < got.length; i++) {
      sum += (got[i] - want[i]).abs();
    }
    final mean = sum / got.length;
    expect(mean, lessThan(0.5), reason: 'среднее расхождение $mean');
    // и узор вообще есть: непрозрачных точек не меньше сотни
    var opaque = 0;
    for (var i = 3; i < want.length; i += 4) {
      if (want[i] > 0) opaque++;
    }
    expect(opaque, greaterThan(100));
  });
}
