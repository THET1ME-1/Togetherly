import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../models/avatar_look.dart';
import 'offline/media_view_cache.dart';

/// Аватары для виджета «Дни вместе»: каждый своей картинкой, натив ставит их
/// в комнатки. Слои и их порядок — [avatarLayers], то же, что рисует
/// [AvatarView] на экране.
class AvatarArt {
  AvatarArt._();

  // Картинки слоёв декодируются на одну сборку и сразу отпускаются: картинка
  // пары собирается редко, а держать в памяти по 2 МБ на слой незачем.
  // Слой вещи из каталога — из постоянного кэша картинок (там же, где его
  // держит экран); не скачался — null, слой пропускается.
  static Future<ui.Image?> _load(AvatarLayer l, Map<String, Future<ui.Image?>> cache) =>
      cache.putIfAbsent(l.url ?? l.path, () async {
        try {
          final url = l.url;
          final bytes = url == null
              ? (await rootBundle.load(l.path)).buffer.asUint8List()
              : await (await OfflineImageCacheManager.instance.getSingleFile(url)).readAsBytes();
          final codec = await ui.instantiateImageCodec(bytes);
          return (await codec.getNextFrame()).image;
        } catch (_) {
          return null;
        }
      });

  /// Рисует аватар в квадрат [dst] холста.
  static Future<void> paintLook(ui.Canvas canvas, AvatarLook look, ui.Rect dst,
      {bool flip = false, required Map<String, Future<ui.Image?>> cache}) async {
    final layers = avatarLayers(look);
    final images = await Future.wait(layers.map((l) => _load(l, cache)));
    canvas.save();
    canvas.translate(dst.left, dst.top);
    if (flip) {
      canvas.translate(dst.width, 0);
      canvas.scale(-1, 1);
    }
    final w = dst.width;
    for (var i = 0; i < layers.length; i++) {
      final l = layers[i], img = images[i];
      if (img == null) continue;
      final paint = ui.Paint()..filterQuality = ui.FilterQuality.high;
      if (l.tint != null) {
        paint.colorFilter = ui.ColorFilter.mode(l.tint!.withValues(alpha: l.opacity), ui.BlendMode.srcIn);
      } else if (l.opacity < 1) {
        paint.color = ui.Color.fromRGBO(0, 0, 0, l.opacity);
      }
      canvas.save();
      final acc = l.acc;
      if (acc != null) {
        // то же преобразование, что у [AvatarView]: сдвиг, поворот и размер
        // вокруг середины рисунка украшения
        final p = look.posOf(acc);
        final o = avatarAccOrigin(acc);
        canvas.translate(p.x * w + o.dx * w, p.y * w + o.dy * w);
        canvas.rotate(p.r * math.pi / 180);
        canvas.scale(p.f ? -p.s : p.s, p.s);
        canvas.translate(-o.dx * w, -o.dy * w);
      }
      canvas.drawImageRect(
        img,
        ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        // причёска — на холсте с запасом, шире квадрата аватара
        l.rectIn(ui.Rect.fromLTWH(0, 0, w, w)),
        paint,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  /// PNG одного аватара для виджета «Дни вместе»: холст художницы стороной
  /// [side] и запас под причёску ([kAvatarHairPad]) с каждой стороны. Свой —
  /// отражённым ([flip]), чтобы в левой комнатке смотреть на стык.
  static Future<Uint8List> avatarPng(AvatarLook look, {required bool flip, double side = 480}) async {
    final pad = side * kAvatarHairPad;
    final full = (side + 2 * pad).roundToDouble();
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec, ui.Rect.fromLTWH(0, 0, full, full));
    final cache = <String, Future<ui.Image?>>{};
    try {
      await paintLook(canvas, look, ui.Rect.fromLTWH(pad, pad, side, side), flip: flip, cache: cache);
      final pic = rec.endRecording();
      final img = await pic.toImage(full.round(), full.round());
      pic.dispose();
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      return bytes!.buffer.asUint8List();
    } finally {
      for (final f in cache.values) {
        (await f)?.dispose();
      }
    }
  }
}
