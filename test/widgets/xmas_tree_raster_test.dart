import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/xmas_tree_geometry.dart';
import 'package:love_app/widgets/xmas/tree_draw.dart';
import 'package:love_app/widgets/xmas/tree_raster.dart';
import 'package:love_app/widgets/xmas/tree_stage.dart';
import 'package:love_app/widgets/xmas/tree_sway.dart';

/// Ёлка в кадре — готовыми картинками, а не вектором (28.11.2026, владелец:
/// «главный экран и ёлка в 1 FPS»). Impeller на Android растр векторной
/// записи не держит: пока на экране что-то движется (Ту, сундук, снег за
/// окном), вся нарисованная кодом ёлка растрировалась заново в каждом кадре,
/// и поток растра вставал для всего приложения. Замер на ноутбуке до
/// починки: кадр плитки главной — 27 мс вектором против 0,6 мс картинкой.
void main() {
  const side = 100.0, dpr = 3.0;
  const parts = ['base', 't3', 't2', 't1', 't0', 'star'];

  Future<double> frameMs(void Function(ui.Canvas c) paint) async {
    const n = 40;
    final w = Stopwatch()..start();
    for (var i = 0; i < n; i++) {
      final r = ui.PictureRecorder();
      paint(ui.Canvas(r));
      final img = await r.endRecording().toImage((side * dpr).round(), (side * dpr).round());
      img.dispose();
    }
    return w.elapsedMicroseconds / 1000 / n;
  }

  // Углы одного круга качания, как их видит XtSway.
  final yaws = [for (var f = 0; f < 420; f += 7) xtSwayYaw(f / 420, 1)];

  test('кадр качающейся ёлки — картинками: в разы дешевле вектора', () async {
    await XtTreeRaster.warm('fir', garland: true, side: side, dpr: dpr);
    var i = 0, j = 0;
    final vector = await frameMs((c) {
      final yaw = yaws[i++ % yaws.length];
      c.scale(dpr * side / kXtSpan);
      c.translate(8, 8);
      for (final p in parts) {
        final pic = xtTreePictures('fir', yaw, garland: true).layers[p];
        if (pic != null) c.drawPicture(pic);
      }
    });
    var vectorFallbacks = 0;
    final raster = await frameMs((c) {
      final yaw = yaws[j++ % yaws.length];
      c.scale(dpr);
      for (final p in parts) {
        if (!XtTreeRaster.paint(c, kind: 'fir', garland: true, part: p, yaw: yaw, side: side, dpr: dpr)) {
          vectorFallbacks++;
        }
      }
    });
    // ignore: avoid_print
    print('кадр: вектор ${vector.toStringAsFixed(2)} мс, картинками ${raster.toStringAsFixed(2)} мс');
    expect(vectorFallbacks, 0, reason: 'после прогрева всё рисуется готовыми кадрами');
    expect(raster, lessThan(vector / 8));
  });

  test('картинками ёлка та же, что вектором: без сдвига и без просвета', () async {
    await XtTreeRaster.warm('fir', garland: true, side: side, dpr: dpr);
    final n = (side * dpr).round();
    Future<Uint8List> shot(void Function(ui.Canvas c) paint) async {
      final r = ui.PictureRecorder();
      paint(ui.Canvas(r));
      final img = await r.endRecording().toImage(n, n);
      final data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      img.dispose();
      return data.buffer.asUint8List();
    }

    Future<Uint8List> vectorAt(double yaw) => shot((c) {
          c.scale(dpr * side / kXtSpan);
          c.translate(8, 8);
          for (final p in parts) {
            final pic = xtTreePictures('fir', yaw, garland: true).layers[p];
            if (pic != null) c.drawPicture(pic);
          }
        });
    Future<Uint8List> rasterAt(double yaw) => shot((c) {
          c.scale(dpr);
          for (final p in parts) {
            XtTreeRaster.paint(c, kind: 'fir', garland: true, part: p, yaw: yaw, side: side, dpr: dpr);
          }
        });
    // Сколько точек ёлки (непрозрачных) и насколько цвета расходятся.
    ({int covered, double diff}) compare(Uint8List a, Uint8List b) {
      var covered = 0, sum = 0.0, count = 0;
      for (var i = 0; i < a.length; i += 4) {
        if (a[i + 3] > 200) {
          covered++;
          if (b[i + 3] < 200) sum += 255; // в картинке просвет на месте ёлки
          for (var k = 0; k < 3; k++) {
            sum += (a[i + k] - b[i + k]).abs();
          }
          count += 4;
        }
      }
      return (covered: covered, diff: sum / count);
    }

    // Середина — та же поза: расхождение только в сглаживании краёв.
    final mid = compare(await vectorAt(kXtYaw), await rasterAt(kXtYaw));
    expect(mid.covered, greaterThan(10000));
    expect(mid.diff, lessThan(0.5), reason: 'без сдвига обрезки: среднее расхождение канала ${mid.diff}');
    // Между позами — переход, а не просвечивающая ёлка.
    final between = XtTreeRaster.poseYaw(4) + (XtTreeRaster.poseYaw(5) - XtTreeRaster.poseYaw(4)) / 2;
    final half = compare(await vectorAt(xtQuantizeYaw(between)), await rasterAt(between));
    // ignore: avoid_print
    print('расхождение с вектором: поза ${mid.diff.toStringAsFixed(2)}, переход ${half.diff.toStringAsFixed(2)} '
        '(из 255), точек ёлки ${mid.covered}');
    expect(half.diff, lessThan(5), reason: 'переход между позами: ${half.diff}');
  });

  test('поза качания: девять поз, середина — обычный поворот', () {
    expect(XtTreeRaster.poseYaw(XtTreeRaster.poses ~/ 2), closeTo(kXtYaw, 1e-9));
    expect(XtTreeRaster.poseAt(kXtYaw), closeTo(XtTreeRaster.poses ~/ 2, 1e-9));
    expect(XtTreeRaster.poseAt(xtSwayYaw(0.25, 1)), closeTo(XtTreeRaster.poses - 1, 0.05));
    expect(XtTreeRaster.poseAt(xtSwayYaw(0.75, 1)), closeTo(0, 0.05));
    // Дальше размаха — крайняя поза, а не выход за массив.
    expect(XtTreeRaster.poseAt(kXtYaw + 1), XtTreeRaster.poses - 1);
    expect(XtTreeRaster.poseAt(kXtYaw - 1), 0);
  });

  test('слой обрезан по своим краям: память меньше полного кадра', () async {
    await XtTreeRaster.warm('fir', garland: true, side: 300, dpr: 3);
    final full = (300 * 3) * (300 * 3) * 4 * parts.length;
    final used = XtTreeRaster.bytesFor('fir', garland: true, side: 300, dpr: 3, pose: XtTreeRaster.poses ~/ 2);
    // ignore: avoid_print
    print('поза ёлки во весь экран: ${(used / 1e6).toStringAsFixed(1)} МБ против ${(full / 1e6).toStringAsFixed(1)} МБ без обрезки');
    expect(used, lessThan(full ~/ 3));
  });
}
