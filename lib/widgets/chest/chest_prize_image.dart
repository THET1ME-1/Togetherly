import 'package:flutter/material.dart';

import '../../models/avatar_frame.dart';
import '../../models/chest.dart';
import '../../services/catalog_service.dart';
import '../../services/pb_auth_service.dart';
import '../common/guide_mascot.dart';
import '../../services/pocketbase_service.dart';
import '../avatar_widget.dart';
import '../common/badge_image.dart';
import '../common/coin_image.dart';
import '../common/gift_image.dart';
import '../xmas/tree_stage.dart' show XtArt;

/// Неподвижный кадр сундука из сборки — пока живой едет из каталога.
const String kChestStill = 'assets/images/gifts/chest.webp';

/// Картинка приза сундука, живая: монета TY, подарок, билет Togetherly+ или
/// рамка — на твоей же аватарке, чтобы сразу было видно, как она сидит.
///
/// [side] — сторона рисунка, как у [GiftImage]: файл с полем 176/144 рисуется
/// крупнее и выходит за квадрат, поэтому приз в сундуке занимает ровно то
/// место, что на макете.
class ChestPrizeImage extends StatelessWidget {
  const ChestPrizeImage(this.prize, {super.key, required this.side, this.animated = true});

  final ChestPrize prize;
  final double side;

  /// false — неподвижный кадр: девять вещей на прилавке ярмарки разом.
  final bool animated;

  /// Превью: картинки с диска вместо каталога сервера.
  @visibleForTesting
  static Widget Function(ChestPrize prize, double side)? debugArt;

  @override
  Widget build(BuildContext context) {
    final debug = debugArt;
    if (debug != null) return debug(prize, side);
    switch (prize.kind) {
      case ChestPrizeKind.coins:
        // У CoinImage сторона — весь файл вместе с полем.
        final full = side * 176 / 144;
        return SizedBox.square(
          dimension: side,
          child: OverflowBox(
            maxWidth: full,
            maxHeight: full,
            child: CoinImage(side: full, animated: animated),
          ),
        );
      case ChestPrizeKind.gift:
        return GiftImage(prize.key, side: side, animated: animated);
      case ChestPrizeKind.plus:
      case ChestPrizeKind.plusTrial:
        return GiftImage('chest_plus', side: side, animated: animated);
      case ChestPrizeKind.badge:
        return BadgeImage(prize.badge?.id, side: side, animated: animated);
      case ChestPrizeKind.wear:
        // Значок вещи Ту из каталога (`tuw_<вещь>_icon`).
        final icon = CatalogService.instance.wearItem(prize.key)?.iconKey;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final url = icon == null || icon.isEmpty ? null : catalogArtUrl(icon, artDecodeBucket(side * dpr));
        return url == null
            ? SizedBox.square(dimension: side, child: Icon(Icons.checkroom, size: side * 0.6))
            : catalogArtImage(url, side: side, decode: artDecodeBucket(side * dpr));
      case ChestPrizeKind.toy:
        // Ёлочная игрушка — картинка листа выбора (`xt_pick_<ключ>`).
        final toy = CatalogService.instance.xmasToy(prize.toyKey ?? prize.key);
        return XtArt(toy?.pickArt ?? 'xt_pick_${prize.toyKey ?? prize.key}', side: side, still: !animated);
      case ChestPrizeKind.frame:
        // Рамка крупнее аватарки: вся картинка рамки занимает [side].
        final avatar = side / AvatarFrame.scale;
        return SizedBox.square(
          dimension: side,
          child: Center(
            child: AvatarWidget(
              uid: PocketBaseService().userId ?? '',
              name: PbAuthService().currentProfile()?['displayName'] as String?,
              size: avatar,
              primary: Theme.of(context).colorScheme.primary,
              frame: prize.frameKey ?? '',
            ),
          ),
        );
    }
  }
}

/// Приз, вылетающий из сундука, в кадре [spot] дорожки [kChestPrizeTrack]
/// (доли стороны сцены [stage]: левый край, верх, сторона).
///
/// Картинка рисуется ОДИН раз в конечном размере, а рост — масштабом при
/// отрисовке. Пока размер приза менялся каждые 60 мс, у картинки менялся
/// размер декодирования, и она перезагружалась на каждом кадре: между
/// загрузками — пусто, приз мигал «есть — нет» всё время подъёма (жалоба
/// 28.09.2026).
class ChestPrizeFlight extends StatelessWidget {
  const ChestPrizeFlight({super.key, required this.prize, required this.spot, required this.stage, this.peak});

  final ChestPrize prize;
  final List<double> spot;
  final double stage;

  /// Самая крупная доля приза на своей дорожке; null — дорожка обычного
  /// сундука. У сезонного дорожка приходит с сервера, и её пик свой.
  final double? peak;

  /// Самый крупный размер приза на дорожке — в нём картинка и декодируется.
  static final double maxShare = trackPeak(kChestPrizeTrack);

  static double trackPeak(List<List<double>?> track) =>
      track.fold<double>(0, (m, s) => s == null ? m : (s[2] > m ? s[2] : m));

  @override
  Widget build(BuildContext context) {
    final full = (peak ?? maxShare) * stage;
    return Positioned(
      left: spot[0] * stage,
      top: spot[1] * stage,
      width: spot[2] * stage,
      height: spot[2] * stage,
      child: FittedBox(
        fit: BoxFit.contain,
        clipBehavior: Clip.none,
        child: SizedBox.square(dimension: full, child: ChestPrizeImage(prize, side: full)),
      ),
    );
  }
}
