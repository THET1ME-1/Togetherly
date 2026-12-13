import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/avatar_look.dart';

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
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(builder: (context, c) {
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
      }),
    );
  }

  Widget _layer(AvatarLayer l, double w, int cache) {
    Widget img = Image.asset(
      l.path,
      fit: BoxFit.fill,
      cacheWidth: cache,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      color: l.tint,
      colorBlendMode: l.tint == null ? null : BlendMode.srcIn,
      excludeFromSemantics: true,
    );
    if (l.opacity < 1) img = Opacity(opacity: l.opacity, child: img);
    final acc = l.acc;
    if (acc == null) return img;
    final p = look.posOf(acc);
    final o = kAvatarAccOrigin[acc] ?? const Offset(0.5, 0.5);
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

/// Двое, как на виджете «Дни вместе»: я слева отражён, партнёр справа.
class AvatarCouple extends StatelessWidget {
  final AvatarLook me;
  final AvatarLook partner;
  const AvatarCouple({super.key, required this.me, required this.partner});

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: kCoupleArtSize.width / kCoupleArtSize.height,
      child: LayoutBuilder(builder: (context, c) {
        final r = coupleRects(Size(c.maxWidth, c.maxHeight));
        return ClipRect(
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fromRect(rect: r.me, child: AvatarView(look: me, flip: true)),
              Positioned.fromRect(rect: r.partner, child: AvatarView(look: partner)),
            ],
          ),
        );
      }),
    );
  }
}
