// Страны на глобусе тем же рисовальщиком, что на экране:
//   flutter test test/goldens/countries_globe_preview.dart  → build/countries/
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/globe_math.dart';
import 'package:love_app/models/pair_countries.dart';
import 'package:love_app/services/map/country_shapes.dart';
import 'package:love_app/services/map/map_tiles.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/map/country_colors.dart';
import 'package:love_app/widgets/map/country_layer.dart';
import 'package:love_app/widgets/map/globe_view.dart';

const previewKinds = {
  'MDA': CountryKind.together, 'ROU': CountryKind.together, 'BGR': CountryKind.together,
  'UKR': CountryKind.apart, 'HUN': CountryKind.apart,
  'DEU': CountryKind.me, 'AUT': CountryKind.me, 'EGY': CountryKind.me,
  'POL': CountryKind.partner, 'CZE': CountryKind.partner, 'GRC': CountryKind.partner,
  'ITA': CountryKind.wantBoth, 'ISL': CountryKind.want, 'ESP': CountryKind.want, 'MLT': CountryKind.me,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('глобус в темах', () async {
    final shapes = CountryShapes.parse(await rootBundle.load('assets/map/countries.bin'));
    const w = 390.0, h = 520.0;
    final looks = <(AppTheme, CountryFilter?, double, String?)>[
      (AppThemes.newYear, null, 560, null),
      (AppThemes.newYear, CountryFilter.together, 560, null),
      (AppThemes.newYearDark, null, 560, 'ROU'),
      (AppThemes.all[0], null, 560, null),
      (AppThemes.all[2], null, 560, null),
      (AppThemes.coffeeDark, null, 180, null),
    ];
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(2);
    for (final (i, l) in looks.indexed) {
      final cs = ProfileTheme.schemeFor(l.$1), pal = MapTiles.paletteOf(l.$1);
      c.save();
      c.translate(i * (w + 8), 0);
      c.clipRect(const Rect.fromLTWH(0, 0, w, h));
      c.drawColor(cs.surface, BlendMode.src);
      final scene = GlobeScene.globe(GlobeFrame(lat: 47, lon: 21, radius: l.$3, center: const Offset(w / 2, h / 2), tilt: 0));
      final sw = Stopwatch()..start();
      GlobePainter(
        scene: scene,
        land: const [],
        palette: pal,
        arc: const [],
        countries: CountryLayer(shapes: shapes, kinds: previewKinds, colors: CountryColors.of(cs, pal), filter: l.$2, selected: l.$4, hearts: l.$2 == null ? 0 : 1),
      ).paint(c, const Size(w, h));
      debugPrint('${l.$1.name}: ${sw.elapsedMicroseconds / 1000} мс');
      c.restore();
    }
    final img = await rec.endRecording().toImage(((w + 8) * looks.length * 2).round(), (h * 2).round());
    Directory('build/countries').createSync(recursive: true);
    File('build/countries/globe.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
  });
}
