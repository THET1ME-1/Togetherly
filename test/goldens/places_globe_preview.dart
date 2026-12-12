// Глобус «Наших мест» для макета — тем же GlobePainter, что на экране «Где мы»:
//
//   flutter test test/goldens/places_globe_preview.dart
//
// Картинки ложатся в build/places-globe/, рядом places.json — где на картинке
// стоят места (в точках картинки), чтобы макет поставил метки точно.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/globe_math.dart';
import 'package:love_app/services/map/map_tiles.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/map/globe_view.dart';
import 'package:love_app/widgets/map/land_shapes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Места примера: Кишинёв (дом), Париж, Крит, Луксор, Одесса, Карпаты, Стамбул.
  const places = {
    'home': (47.0105, 28.8638),
    'paris': (48.8566, 2.3522),
    'crete': (35.24, 24.81),
    'luxor': (25.69, 32.64),
    'odesa': (46.48, 30.72),
    'carpathians': (48.16, 24.50),
    'istanbul': (41.01, 28.98),
  };

  Future<void> render(String name, {required double lat, required double lon, required double size, required double radius, required Offset center, required double width, required double height, bool dark = false}) async {
    final land = LandShapes.parse(await rootBundle.load('assets/map/land_50m.bin'));
    final palette = MapTiles.paletteOf(AppThemes.newYear);
    const scale = 3.0;
    final frame = GlobeFrame(lat: lat, lon: lon, radius: radius, center: center, tilt: 0);
    final scene = GlobeScene.globe(frame);
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(scale);
    GlobePainter(scene: scene, land: land, palette: palette, arc: const []).paint(canvas, Size(width, height));
    final img = await rec.endRecording().toImage((width * scale).round(), (height * scale).round());
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/places-globe').createSync(recursive: true);
    File('build/places-globe/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    final at = <String, Object>{};
    for (final e in places.entries) {
      final v = Vec3.fromLatLng(e.value.$1, e.value.$2);
      if (scene.basis.depth(v) < 0) continue;
      final p = scene.basis.project(v, radius, center);
      at[e.key] = [double.parse(p.dx.toStringAsFixed(1)), double.parse(p.dy.toStringAsFixed(1))];
    }
    File('build/places-globe/$name.json').writeAsStringSync(jsonEncode(at));
  }

  test('цвета темы', () {
    final cs = ProfileTheme.schemeFor(AppThemes.newYear);
    String h(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final m = {
      'primary': cs.primary, 'onPrimary': cs.onPrimary, 'primaryContainer': cs.primaryContainer,
      'onPrimaryContainer': cs.onPrimaryContainer, 'secondaryContainer': cs.secondaryContainer,
      'tertiary': cs.tertiary, 'tertiaryContainer': cs.tertiaryContainer, 'onTertiaryContainer': cs.onTertiaryContainer,
      'surface': cs.surface, 'onSurface': cs.onSurface, 'onSurfaceVariant': cs.onSurfaceVariant,
      'surfaceContainer': cs.surfaceContainer, 'surfaceContainerHigh': cs.surfaceContainerHigh,
      'surfaceContainerHighest': cs.surfaceContainerHighest, 'outlineVariant': cs.outlineVariant,
    };
    File('build/places-globe/scheme.json').writeAsStringSync(jsonEncode(m.map((k, v) => MapEntry(k, h(v)))));
  });

  test('глобус мест', () async {
    // Экран: шар под верхней панелью, низ уходит под ленту карточек.
    await render('screen', lat: 42, lon: 21, size: 0, radius: 310, center: const Offset(195, 372), width: 390, height: 844);
    // Карточка главной: полшара из-под низа.
    await render('card', lat: 40, lon: 22, size: 0, radius: 150, center: const Offset(258, 170), width: 360, height: 176);
  });
}
