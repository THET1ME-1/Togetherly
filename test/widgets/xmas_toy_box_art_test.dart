import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/xmas/toy_box_art.dart';
import 'package:love_app/widgets/xmas/toy_boxes.dart';
import 'package:love_app/widgets/xmas/tree_art_disk.dart';
import 'package:love_app/widgets/xmas/tree_raster.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('рисунок коробок не менялся без новой версии картинок', () {
    final src = File('lib/widgets/xmas/toy_boxes.dart').readAsStringSync();
    // Только сами рисунки: от чисел коробок до качающейся части и крышка с бантом.
    String cut(String a, String b) => src.substring(src.indexOf(a), src.indexOf(b));
    final art = cut('class XtToyBoxSpec', '/// Ничего не рисует: решает') + cut('class _StringPainter', '/// Плавный вдох-выдох');
    // Правил рисунок: подними XtToyBoxArt.version и впиши сюда новую пару.
    expect((XtToyBoxArt.version, sha1.convert(art.codeUnits).toString()), (1, '0e71ae02870f8268499c2c8cb30f60342d827bbe'));
  });

  test('заготовка с главной — на диске, экран ёлки её не рисует', () async {
    final dir = await Directory.systemTemp.createTemp('xb');
    addTearDown(() => dir.delete(recursive: true));
    XtTreeArtDisk.debugReset(() async => dir);
    XtTreeRaster.yieldFrame = () async {};
    XtToyBoxArt.debugClear();
    await xtPrepareBoxes(side: 200, dpr: 2);
    final drawn = XtToyBoxArt.debugDrawn;
    expect(drawn, kXtToyBoxes.length * 5);
    await xtPrepareBoxes(side: 200, dpr: 2);
    expect(XtToyBoxArt.debugDrawn, drawn, reason: 'второй раз не рисуем');
  });
}
