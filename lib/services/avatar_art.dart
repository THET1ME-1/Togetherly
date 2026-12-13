import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../models/avatar_look.dart';

/// Картинка пары для виджета «Дни вместе» из двух аватаров (PNG 1024×465,
/// как прежние `widget_couple_*`). Слои и их порядок — [avatarLayers], то же,
/// что рисует [AvatarView] на экране.
class AvatarArt {
  AvatarArt._();

  // Картинки слоёв декодируются на одну сборку и сразу отпускаются: картинка
  // пары собирается редко, а держать в памяти по 2 МБ на слой незачем.
  static Future<ui.Image> _load(String path, Map<String, Future<ui.Image>> cache) => cache.putIfAbsent(path, () async {
        final data = await rootBundle.load(path);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        return (await codec.getNextFrame()).image;
      });

  /// Рисует аватар в квадрат [dst] холста.
  static Future<void> paintLook(ui.Canvas canvas, AvatarLook look, ui.Rect dst,
      {bool flip = false, required Map<String, Future<ui.Image>> cache}) async {
    final layers = avatarLayers(look);
    final images = await Future.wait(layers.map((l) => _load(l.path, cache)));
    canvas.save();
    canvas.translate(dst.left, dst.top);
    if (flip) {
      canvas.translate(dst.width, 0);
      canvas.scale(-1, 1);
    }
    final w = dst.width;
    for (var i = 0; i < layers.length; i++) {
      final l = layers[i], img = images[i];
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
        final o = kAvatarAccOrigin[acc] ?? const ui.Offset(0.5, 0.5);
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

  /// PNG пары: я слева (отражён), партнёр справа.
  static Future<Uint8List> couplePng(AvatarLook me, AvatarLook partner) async {
    final size = kCoupleArtSize;
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec, ui.Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.clipRect(ui.Rect.fromLTWH(0, 0, size.width, size.height));
    final r = coupleRects(size);
    final cache = <String, Future<ui.Image>>{};
    try {
      await paintLook(canvas, me, r.me, flip: true, cache: cache);
      await paintLook(canvas, partner, r.partner, cache: cache);
      final pic = rec.endRecording();
      final img = await pic.toImage(size.width.round(), size.height.round());
      pic.dispose();
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      return bytes!.buffer.asUint8List();
    } finally {
      for (final f in cache.values) {
        (await f).dispose();
      }
    }
  }
}
