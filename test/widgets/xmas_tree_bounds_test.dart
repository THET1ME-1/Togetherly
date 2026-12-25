import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/xmas/tree_art_disk.dart';
import 'package:love_app/widgets/xmas/tree_bounds.dart';
import 'package:love_app/widgets/xmas/tree_raster.dart';

void main() {
  test('зашитые края слоёв совпадают с рисунком', () async {
    for (final kind in const ['fir', 'snowy']) {
      for (final garland in const [true, false]) {
        final real = await XtTreeRaster.debugMeasured(kind, garland);
        for (final e in real.entries) {
          expect(kXtLayerBounds['$kind|$garland|${e.key}'], e.value,
              reason: 'перезапусти flutter test test/tools/tree_bounds.dart');
        }
      }
    }
  });

  test('рисунок ёлки поменяли — версия файлов на телефоне тоже', () {
    final src = [
      for (final f in ['lib/widgets/xmas/tree_draw.dart', 'lib/models/xmas_tree_geometry.dart']) ...File(f).readAsBytesSync(),
    ];
    // Правил рисунок: подними XtTreeArtDisk.version и впиши сюда новую пару.
    expect((XtTreeArtDisk.version, sha1.convert(src).toString()), (1, '78c3c24dbc131a739d474b2c0ae6785681e464a2'));
  });

  test('первый кадр ёлки — не вектором, второй запуск — с диска', () async {
    final dir = await Directory.systemTemp.createTemp('xt');
    addTearDown(() => dir.delete(recursive: true));
    XtTreeArtDisk.debugReset(() async => dir);
    XtTreeRaster.debugClear();
    bool paint() {
      final c = ui.Canvas(ui.PictureRecorder());
      return [
        for (final p in ['base', 't3', 't2', 't1', 't0', 'star'])
          XtTreeRaster.paint(c, kind: 'fir', garland: true, part: p, yaw: 0, side: 100, dpr: 3, sways: false),
      ].every((ok) => ok);
    }

    expect(paint(), isTrue, reason: 'ни один слой не ушёл в вектор');
    await XtTreeRaster.debugIdle();
    await XtTreeRaster.debugSaved();
    expect(XtTreeRaster.debugCached(side: 100, dpr: 3), 6);
    final files = Directory('${dir.path}/xmas_tree/v${XtTreeArtDisk.version}').listSync();
    expect(files, hasLength(6));

    // Новый запуск: рисунок не строится вовсе.
    XtTreeRaster.debugClear();
    final drawn = XtTreeRaster.debugDrawn;
    expect(paint(), isTrue);
    await XtTreeRaster.debugIdle();
    expect(XtTreeRaster.debugCached(side: 100, dpr: 3), 6);
    expect(XtTreeRaster.debugDrawn, drawn);
  });
}
