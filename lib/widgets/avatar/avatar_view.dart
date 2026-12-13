import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../models/avatar_look.dart';
import '../../services/offline/media_view_cache.dart';

/// Аватар на экране: слои художницы стопкой, маски закрашены своим цветом.
/// Порядок и цвета берёт [avatarLayers] — тот же, что у картинки виджета
/// ([AvatarArt]), поэтому на экране и на столе одно и то же.
///
/// [flip] — отразить: в виджете «я» слева и смотрю вправо, а нарисована голова
/// лицом влево.
class AvatarView extends StatelessWidget {
  final AvatarLook look;
  final bool flip;

  /// Без волос — для кнопок серёг: причёска, закрывающая ухо, прячет серьгу,
  /// и на кнопке было бы не видно, что выбираешь.
  final bool hideHair;

  const AvatarView({super.key, required this.look, this.flip = false, this.hideHair = false});

  @override
  Widget build(BuildContext context) {
    // Каталог вещей догружается после запуска: вещь из него встаёт на место
    // замены, как только запись пришла.
    return AspectRatio(
      aspectRatio: 1,
      child: ListenableBuilder(listenable: AvatarCatalog.instance, builder: (context, _) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        // Декодируем ровно под размер на экране: 768 на каждой маленькой
        // кнопке — сотни мегабайт картинок на экране выбора причёски.
        final cache = (w * dpr).ceil().clamp(64, 768);
        final layers = [
          for (final l in avatarLayers(look))
            if (!hideHair || !l.asset.startsWith('hair_')) l,
        ];
        final canvas = Rect.fromLTWH(0, 0, w, w);
        // Причёски шире холста (чёлка и хвост выходят за его край), поэтому
        // стопка не обрезается: обрезает тот, кто ставит аватар.
        final stack = Stack(
          clipBehavior: Clip.none,
          children: [
            for (final l in layers)
              Positioned.fromRect(
                rect: l.rectIn(canvas),
                child: _layer(l, w, l.decodeSide(cache)),
              ),
          ],
        );
        return flip ? Transform.flip(flipX: true, child: stack) : stack;
      })),
    );
  }

  /// Вшитый слой — из сборки, слой вещи из каталога — из постоянного кэша
  /// картинок (без сети рисуется то, что уже видели).
  static ImageProvider _provider(AvatarLayer l, int cache) {
    final url = l.url;
    final base = url == null ? AssetImage(l.path) as ImageProvider : CachedNetworkImageProvider(url, cacheManager: OfflineImageCacheManager.instance);
    return ResizeImage(base, width: cache, allowUpscaling: false);
  }

  Widget _layer(AvatarLayer l, double w, int cache) {
    Widget img = Image(
      image: _provider(l, cache),
      fit: BoxFit.fill,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      color: l.tint,
      colorBlendMode: l.tint == null ? null : BlendMode.srcIn,
      excludeFromSemantics: true,
      // Слой из каталога ещё не скачался или сети нет — пусто, а не значок ошибки.
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    if (l.opacity < 1) img = Opacity(opacity: l.opacity, child: img);
    final acc = l.acc;
    if (acc == null) return img;
    final p = look.posOf(acc);
    final o = avatarAccOrigin(acc);
    final m = Matrix4.identity()
      ..translateByDouble(p.x * w, p.y * w, 0, 1)
      ..rotateZ(p.r * math.pi / 180)
      ..scaleByDouble(p.f ? -p.s : p.s, p.s, 1, 1);
    return Transform(
      alignment: Alignment(o.dx * 2 - 1, o.dy * 2 - 1),
      transform: m,
      child: img,
    );
  }
}

