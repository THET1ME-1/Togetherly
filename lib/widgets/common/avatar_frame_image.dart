import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../models/avatar_frame.dart';
import '../../services/catalog_service.dart';
import '../../services/offline/media_view_cache.dart';
import 'ambient_image.dart';

/// Рамка поверх аватарки стороны [avatarSize].
///
/// Картинка рамки в [AvatarFrame.scale] раза больше аватарки и выступает за
/// её край; раскладку это не трогает — место занимает ровно аватарка.
/// Анимация приходит с сервера (каталог), пока она грузится или сети нет —
/// неподвижный кадр из сборки, а у рамок новее сборки — скачанный раньше
/// неподвижный кадр из дискового кэша.
class AvatarFrameImage extends StatelessWidget {
  const AvatarFrameImage(
    this.frameKey, {
    super.key,
    required this.avatarSize,
    this.animated = true,
  });

  final String frameKey;
  final double avatarSize;
  final bool animated;

  // fit: BoxFit.contain у каждой картинки обязателен. Без него Flutter рисует
  // её по BoxFit.scaleDown: файл меньше квадрата рамки (кадр из сборки 256
  // точек, анимация 384) не растягивается и ложится в середину, то есть рамка
  // выходит меньше самой аватарки. Предел декодирования картинку не
  // увеличивает (ResizeImage без allowUpscaling), так что спасает только fit.

  /// Мельче этого аватарка рисуется в строках и списках, где живая рамка у
  /// каждой строки только мельтешит и ест память на декодирование кадров.
  static const double _minAnimated = 32;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CatalogService.instance,
      builder: (context, _) {
        final side = avatarSize * AvatarFrame.scale;
        final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
        final decode = (side * dpr).round();
        final frame = AvatarFrame.byKey(frameKey);
        final still = !animated ||
            avatarSize < _minAnimated ||
            (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
        final url = frame?.urlFor(side, animated: !still);

        Widget fallback() {
          final asset = AvatarFrame.assetFor(frameKey);
          if (asset != null) {
            return Image.asset(
              asset,
              width: side,
              height: side,
              fit: BoxFit.contain,
              cacheWidth: decode,
              gaplessPlayback: true,
            );
          }
          final stillUrl = frame?.stillUrl;
          if (stillUrl == null || stillUrl == url) {
            return SizedBox.square(dimension: side);
          }
          return CachedNetworkImage(
            cacheManager: OfflineImageCacheManager.instance,
            imageUrl: stillUrl,
            width: side,
            height: side,
            fit: BoxFit.contain,
            memCacheWidth: decode,
            fadeInDuration: Duration.zero,
            placeholder: (_, _) => SizedBox.square(dimension: side),
            errorWidget: (_, _, _) => SizedBox.square(dimension: side),
          );
        }

        // Живая рамка меняет кадры от общих часов анимаций: рамка аватарки в
        // шапке главной видна всегда, и свой таймер кадров у неё держал экран
        // на кадре за кадром (замер 29.11.2026).
        final child = url == null
            ? fallback()
            : AmbientNetworkImage(
                url,
                width: side,
                height: side,
                fit: BoxFit.contain,
                decodeWidth: decode,
                decodeHeight: decode,
                placeholder: fallback(),
                errorWidget: fallback(),
              );

        return IgnorePointer(
          child: SizedBox.square(
            dimension: avatarSize,
            child: OverflowBox(maxWidth: side, maxHeight: side, child: child),
          ),
        );
      },
    );
  }
}
