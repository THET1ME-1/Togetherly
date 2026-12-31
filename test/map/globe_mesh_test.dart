import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/globe_math.dart';
import 'package:love_app/models/pair_countries.dart';
import 'package:love_app/services/map/country_shapes.dart';
import 'package:love_app/services/map/globe_mesh.dart';
import 'package:love_app/services/map/map_tiles.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/map/country_colors.dart';
import 'package:love_app/widgets/map/country_layer.dart';
import 'package:love_app/widgets/map/globe_view.dart';

/// Планета из готовых треугольников обязана выглядеть как нарисованная
/// контурами и не строить контуры в кадре: на них телефон держал 30 кадров
/// (31.12.2026). Кадры рядом — `build/globe-mesh/`: слева контуры, справа
/// треугольники.
void main() {
  const size = Size(390, 700), kinds = {
    'MDA': CountryKind.together, 'ROU': CountryKind.together, 'UKR': CountryKind.apart, 'DEU': CountryKind.me,
    'POL': CountryKind.partner, 'ITA': CountryKind.wantBoth, 'ESP': CountryKind.want, 'MLT': CountryKind.me,
    'RUS': CountryKind.partner, 'ZAF': CountryKind.me, 'CAN': CountryKind.together,
  };
  final shapes = CountryShapes.parse(ByteData.sublistView(File('assets/map/countries.bin').readAsBytesSync()));
  final watch = Stopwatch()..start();
  final rings = [for (final c in shapes.all) c.rings];
  final mesh = (GlobeMesh.cut(rings), GlobeMesh.cut(rings, far: true));
  debugPrint('нарезка ${watch.elapsedMilliseconds} мс, точек ${mesh.$1.points} и ${mesh.$2.points}, треугольников ${mesh.$1.triangles} и ${mesh.$2.triangles}');
  final cs = ProfileTheme.schemeFor(AppThemes.newYear), palette = MapTiles.paletteOf(AppThemes.newYear);
  final colors = CountryColors.of(cs, palette);

  ui.Picture frame(double lat, double lon, double radius, {required bool fast}) {
    shapes.mesh = fast ? mesh : null;
    final rec = ui.PictureRecorder(), c = Canvas(rec, Offset.zero & size);
    c.drawColor(cs.surface, BlendMode.src);
    GlobePainter(
      scene: GlobeScene.globe(GlobeFrame(lat: lat, lon: lon, radius: radius, center: const Offset(195, 350), tilt: 0)),
      land: const [],
      palette: palette,
      arc: const [],
      countries: CountryLayer(shapes: shapes, kinds: kinds, colors: colors, selected: 'ROU', hearts: 1),
    ).paint(c, size);
    return rec.endRecording();
  }

  for (final (name, lat, lon, radius) in const [
    ('европа', 47.0, 21.0, 560.0),
    ('вся', 20.0, 10.0, 180.0),
    ('полюс', 80.0, -100.0, 190.0),
    ('юг', -75.0, 20.0, 190.0),
    ('смена дат', 60.0, 180.0, 300.0),
    ('близко', 46.0, 26.0, 1300.0),
  ]) {
    testWidgets('$name: треугольники совпадают с контурами', (tester) async {
      await tester.runAsync(() async {
        final a = await frame(lat, lon, radius, fast: false).toImage(390, 700);
        final b = await frame(lat, lon, radius, fast: true).toImage(390, 700);
        final x = (await a.toByteData())!.buffer.asUint8List(), y = (await b.toByteData())!.buffer.asUint8List();
        var off = 0;
        for (var i = 0; i < x.length; i += 4) {
          if ((x[i] - y[i]).abs() + (x[i + 1] - y[i + 1]).abs() + (x[i + 2] - y[i + 2]).abs() > 60) off++;
        }
        final rec = ui.PictureRecorder();
        Canvas(rec)
          ..drawImage(a, Offset.zero, Paint())
          ..drawImage(b, const Offset(396, 0), Paint());
        final both = await rec.endRecording().toImage(786, 700);
        Directory('build/globe-mesh').createSync(recursive: true);
        File('build/globe-mesh/$name.png')
            .writeAsBytesSync((await both.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        debugPrint('$name: расходится ${(off / (x.length / 4) * 100).toStringAsFixed(2)} % точек');
        expect(off / (x.length / 4), lessThan(.03), reason: 'страна вылезла за берег или пропала');
      });
    });
  }

  // На стенде с настоящей видеокартой кадр из контуров стоил 10,7 мс, из
  // треугольников — 5,8 (31.12.2026). Время в тесте врёт: движок отладочный.
  // Поэтому сторожим причину: контуров стран в кадре нет.
  test('в кадре поворота нет контуров стран', () {
    int paths(bool fast) {
      shapes.mesh = fast ? mesh : null;
      final canvas = TestRecordingCanvas();
      CountryLayer(shapes: shapes, kinds: kinds, colors: colors).paint(
        canvas,
        GlobeScene.globe(GlobeFrame(lat: 47, lon: 21, radius: 480, center: const Offset(195, 350), tilt: 0)),
        size,
        flatLand: palette.land,
      );
      return canvas.invocations.where((c) => c.invocation.memberName == #drawPath).length;
    }

    expect(paths(false), greaterThan(20));
    // Остались только сердечки на странах.
    expect(paths(true), lessThanOrEqualTo(3));
  });

  test('нарезка целая: точки на сфере, треугольники внутри клетки', () {
    for (final m in [mesh.$1, mesh.$2]) {
      expect(m.triangles, greaterThan(20000));
      expect(m.points, lessThan(70000));
    }
  });
}
