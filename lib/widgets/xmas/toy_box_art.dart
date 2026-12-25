import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'tree_art_disk.dart';
import 'tree_raster.dart' show XtTreeRaster;

/// Готовые картинки частей коробок под ёлкой.
///
/// Рисовались прямо при открытии экрана, все двенадцать разом: первый кадр
/// ёлки держался 114–135 мс каждый запуск, без коробок — 28 (замер
/// выключателями на телефоне, 25.12.2026). Теперь лежат на диске рядом со
/// слоями ёлки, а без файла рисуются по одной, с кадром экрана между ними.
class XtToyBoxArt {
  XtToyBoxArt._();

  /// Меняется вместе с рисунком коробок. Сторож — `xmas_toy_box_art_test.dart`.
  static const int version = 1;

  /// Запас вокруг поля: крышка, бант и бирка выходят за край коробки.
  static const double pad = 0.3;

  static final Map<String, ui.Image> _images = {};
  static final Map<String, Future<void>> _asked = {};

  /// Растёт с каждой готовой картинкой.
  static final ValueNotifier<int> ready = ValueNotifier(0);

  static (int, int) _pixels(Size size, double px) => (
        (size.width * (1 + 2 * pad) * px).ceil(),
        (size.height * (1 + 2 * pad) * px).ceil(),
      );

  /// Чёткость приходит из вёрстки с хвостом после запятой: без округления
  /// заготовка с главной и экран ёлки расходились бы на точку.
  static double round(double px) => (px * 1000).roundToDouble() / 1000;

  static String _key(String part, int w, int h) => 'box$version|$part|$w|$h';

  /// Картинка части или null: ещё готовится, [ready] скажет.
  static ui.Image? take(String part, CustomPainter inner, Size size, double px) {
    final (w, h) = _pixels(size, px);
    final key = _key(part, w, h);
    final have = _images[key];
    if (have == null) unawaited(_asked[key] ??= _load(key, inner, size, px, w, h));
    return have;
  }

  /// Нарисовать сразу: бирка мелкая, а число на ней меняется при человеке.
  static ui.Image now(String part, CustomPainter inner, Size size, double px) {
    final (w, h) = _pixels(size, px);
    return _images[_key(part, w, h)] ??= _record(inner, size, px, (pic) => pic.toImageSync(w, h));
  }

  /// Положить на диск то, чего там нет. В памяти ничего не остаётся: экран
  /// ёлки за сеанс открывают не все.
  static Future<void> prepare(List<(String, CustomPainter, Size)> parts, double px) async {
    for (final (part, inner, size) in parts) {
      final (w, h) = _pixels(size, px);
      final key = _key(part, w, h);
      if (_images.containsKey(key) || await XtTreeArtDisk.has(key)) continue;
      final img = await _draw(inner, size, px, w, h);
      await XtTreeArtDisk.write(key, img);
      img.dispose();
      await XtTreeRaster.yieldFrame();
    }
  }

  static T _record<T>(CustomPainter inner, Size size, double px, T Function(ui.Picture) use) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)
      ..scale(px)
      ..translate(size.width * pad, size.height * pad);
    inner.paint(c, size);
    final pic = rec.endRecording();
    try {
      return use(pic);
    } finally {
      pic.dispose();
    }
  }

  /// Рисунки идут строго по одному: растр делит поток с кадрами экрана.
  static Future<void> _turn = Future<void>.value();

  @visibleForTesting
  static int debugDrawn = 0;

  static Future<ui.Image> _draw(CustomPainter inner, Size size, double px, int w, int h) {
    final mine = _turn.then((_) async {
      debugDrawn++;
      final img = await _record(inner, size, px, (pic) => pic.toImage(math.max(1, w), math.max(1, h)));
      await XtTreeRaster.yieldFrame();
      return img;
    });
    _turn = mine.then((_) {}, onError: (_) {});
    return mine;
  }

  static Future<void> _load(String key, CustomPainter inner, Size size, double px, int w, int h) async {
    try {
      final saved = await XtTreeArtDisk.read(key, w, h);
      final img = saved ?? await _draw(inner, size, px, w, h);
      _images[key] = img;
      ready.value++;
      if (saved == null) unawaited(XtTreeArtDisk.write(key, img));
    } catch (e) {
      debugPrint('XtToyBoxArt: $key — $e');
      _asked.remove(key);
    }
  }

  @visibleForTesting
  static void debugClear() {
    _images.clear();
    _asked.clear();
  }
}
