import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../models/xmas_tree_geometry.dart';
import 'tree_draw.dart';
import 'tree_stage.dart' show kXtSpan;

/// Ёлка в кадре — готовыми картинками (28.11.2026).
///
/// Векторная запись (`tree_draw.dart`) хороша один раз, но Impeller на
/// Android растр записи не держит: пока на экране что-то движется (Ту,
/// сундук, снег за окном, отсвет камина), вся ёлка с хвоёй и штриховкой
/// растрировалась заново в каждом кадре, и поток растра вставал для всего
/// приложения — владелец: «главный экран и ёлка в 1 FPS». Замер на ноутбуке:
/// кадр плитки главной 27 мс вектором против 0,6 мс картинкой.
///
/// Теперь каждый слой растрируется один раз на позу и размер, обрезанным по
/// своим краям. Поз качания [poses]: между соседними — плавный переход
/// (верхняя поза поверх нижней с долей прозрачности), и движение остаётся
/// плавным. Сверх [budgetBytes] старые кадры уходят.
class XtTreeRaster {
  XtTreeRaster._();

  /// Поз на весь размах качания: середина — обычный поворот.
  static const int poses = 9;

  /// Размах качания по обе стороны, как у `xtSwayYaw`.
  static const double range = 0.07;

  /// Сколько держать готовых кадров всех ёлок: плитка главной, ёлка во весь
  /// экран и архив вместе — около 45 МБ.
  static const int budgetBytes = 64 * 1024 * 1024;

  /// Края слоёв стали известны — слоям пора перерисоваться картинками.
  static final ValueNotifier<int> ready = ValueNotifier(0);

  static double poseYaw(int i) => kXtYaw + range * (2 * i / (poses - 1) - 1);

  /// Поза для поворота [yaw] дробью: 3,4 — между третьей и четвёртой.
  static double poseAt(double yaw) =>
      (((yaw - kXtYaw) / range + 1) / 2 * (poses - 1)).clamp(0, poses - 1).toDouble();

  static final Map<String, ui.Rect> _bounds = {};
  static final Set<String> _measuring = {};
  static final Map<String, ({ui.Image image, int bytes})> _images = {};
  static int _bytes = 0;

  static String _kind(String kind) => kind == 'snowy' ? 'snowy' : 'fir';

  /// Нарисовать слой [part] ёлки при повороте [yaw] на холсте в точках
  /// (сторона ёлки [side]). false — края слоя ещё меряются: этот кадр
  /// рисуй вектором, следующий будет картинкой.
  static bool paint(ui.Canvas canvas,
      {required String kind,
      required bool garland,
      required String part,
      required double yaw,
      required double side,
      required double dpr}) {
    final k = _kind(kind);
    final box = _bounds['$k|$garland|$part'];
    if (box == null) {
      _measure(k, garland);
      return false;
    }
    if (box.isEmpty) return true; // слоя нет (звезду сняли)
    final at = poseAt(yaw);
    final a = at.floor();
    final b = math.min(a + 1, poses - 1);
    final t = at - a;
    // Кадр лежит по сетке точек экрана: рисуется один к одному, без
    // пересэмплирования.
    final pix = _pixelBox(box, side, dpr);
    final dst = ui.Rect.fromLTRB(pix.left / dpr, pix.top / dpr, pix.right / dpr, pix.bottom / dpr);
    void draw(int pose, double opacity) {
      final img = _image(k, garland, part, pose, side, dpr, box);
      final paint = ui.Paint()
        ..filterQuality = ui.FilterQuality.low
        ..color = ui.Color.fromRGBO(0, 0, 0, opacity);
      canvas.drawImageRect(
          img, ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst, paint);
    }

    draw(a, 1);
    // Соседняя поза поверх с долей прозрачности: под ней нижняя целиком,
    // поэтому ёлка на переходе не просвечивает.
    if (b != a && t > 0.02) draw(b, t);
    return true;
  }

  /// Сколько весят кадры всех слоёв позы [pose] (для проверки обрезки).
  @visibleForTesting
  static int bytesFor(String kind,
      {required bool garland, required double side, required double dpr, required int pose}) {
    final k = _kind(kind);
    var sum = 0;
    for (final e in _bounds.entries) {
      if (!e.key.startsWith('$k|$garland|') || e.value.isEmpty) continue;
      final part = e.key.split('|').last;
      final img = _image(k, garland, part, pose, side, dpr, e.value);
      sum += img.width * img.height * 4;
    }
    return sum;
  }

  /// Измерить края и растрировать все позы заранее (тест, прогрев экрана).
  static Future<void> warm(String kind, {required bool garland, required double side, required double dpr}) async {
    final k = _kind(kind);
    await _measure(k, garland);
    for (final e in _bounds.entries.toList()) {
      if (!e.key.startsWith('$k|$garland|') || e.value.isEmpty) continue;
      for (var p = 0; p < poses; p++) {
        _image(k, garland, e.key.split('|').last, p, side, dpr, e.value);
      }
    }
  }

  static ui.Image _image(String k, bool garland, String part, int pose, double side, double dpr, ui.Rect box) {
    final px = (side * dpr).round();
    final key = '$k|$garland|$part|$pose|$px';
    final hit = _images.remove(key);
    if (hit != null) {
      _images[key] = hit;
      return hit.image;
    }
    final s = px / kXtSpan;
    final pix = _pixelBox(box, side, dpr);
    final w = math.max(1, pix.width.round());
    final h = math.max(1, pix.height.round());
    final r = ui.PictureRecorder();
    final c = ui.Canvas(r)
      ..translate(-pix.left, -pix.top)
      ..scale(s)
      ..translate(8, 8);
    final pic = xtTreePictures(k, poseYaw(pose), garland: garland).layers[part];
    if (pic != null) c.drawPicture(pic);
    final rec = r.endRecording();
    final img = rec.toImageSync(w, h);
    rec.dispose();
    final bytes = w * h * 4;
    _images[key] = (image: img, bytes: bytes);
    _bytes += bytes;
    // Нарисованное уже держит свою ссылку на картинку: убирать старые можно.
    while (_bytes > budgetBytes && _images.length > 1) {
      final oldKey = _images.keys.first;
      final old = _images.remove(oldKey)!;
      _bytes -= old.bytes;
      old.image.dispose();
    }
    return img;
  }

  /// Края слоя [box] (единицы холста) в точках экрана, по целым точкам.
  static ui.Rect _pixelBox(ui.Rect box, double side, double dpr) {
    final s = (side * dpr).round() / kXtSpan;
    return ui.Rect.fromLTRB((box.left * s).floorToDouble(), (box.top * s).floorToDouble(),
        (box.right * s).ceilToDouble(), (box.bottom * s).ceilToDouble());
  }

  /// Края каждого слоя в единицах холста ёлки (0…116 с отступом 8):
  /// растр в две точки на единицу при крайних позах и середине, края —
  /// по непрозрачным точкам, с запасом в две единицы.
  static Future<void> _measure(String k, bool garland) async {
    final tag = '$k|$garland';
    if (_bounds.containsKey('$tag|base') || !_measuring.add(tag)) return;
    try {
      const scale = 2.0;
      final n = (kXtSpan * scale).round();
      final found = <String, ui.Rect>{};
      for (final pose in const [0, poses ~/ 2, poses - 1]) {
        final layers = xtTreePictures(k, poseYaw(pose), garland: garland).layers;
        for (final part in layers.keys) {
          final r = ui.PictureRecorder();
          ui.Canvas(r)
            ..scale(scale)
            ..translate(8, 8)
            ..drawPicture(layers[part]!);
          final rec = r.endRecording();
          final img = await rec.toImage(n, n);
          rec.dispose();
          final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
          img.dispose();
          final box = data == null ? ui.Rect.zero : _opaque(data, n);
          found[part] = found[part] == null || found[part]!.isEmpty
              ? box
              : (box.isEmpty ? found[part]! : found[part]!.expandToInclude(box));
        }
      }
      for (final e in found.entries) {
        final b = e.value;
        _bounds['$tag|${e.key}'] = b.isEmpty
            ? ui.Rect.zero
            : ui.Rect.fromLTRB(
                math.max(0, b.left / scale - 2),
                math.max(0, b.top / scale - 2),
                math.min(kXtSpan, b.right / scale + 2),
                math.min(kXtSpan, b.bottom / scale + 2),
              );
      }
      // Слоя нет ни в одной позе (звезда при `star = false` в записи есть) — пустой.
      for (final part in const ['base', 'star']) {
        _bounds.putIfAbsent('$tag|$part', () => ui.Rect.zero);
      }
      ready.value++;
    } finally {
      _measuring.remove(tag);
    }
  }

  /// Прямоугольник непрозрачных точек в растре [data] стороны [n].
  static ui.Rect _opaque(ByteData data, int n) {
    var minX = n, minY = n, maxX = -1, maxY = -1;
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    for (var y = 0; y < n; y++) {
      final row = y * n * 4;
      for (var x = 0; x < n; x++) {
        if (bytes[row + x * 4 + 3] > 8) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }
    if (maxX < 0) return ui.Rect.zero;
    return ui.Rect.fromLTRB(minX.toDouble(), minY.toDouble(), maxX + 1.0, maxY + 1.0);
  }
}
