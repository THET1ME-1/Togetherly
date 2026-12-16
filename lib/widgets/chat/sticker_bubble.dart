import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../models/chat_attachment.dart';
import '../../models/chat_sticker.dart';
import '../../services/offline/media_view_cache.dart';
import '../storage_image.dart';

/// Стикер в ленте чата (16.12.2026): без пузыря, как крупные эмодзи, —
/// картинка 150 точек. Наш — `still.png` набора с сервера, свой — своя
/// картинка из хранилища пары. Эффект на весь экран играет поверх ленты
/// (`StickerFxOverlay`), пузырь его только запускает касанием.
class ChatStickerBubble extends StatelessWidget {
  const ChatStickerBubble({super.key, required this.att, this.size = kChatStickerSize, this.onTap});

  final ChatAttachment att;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget img;
    if (att.sid.isNotEmpty) {
      final info = StickerCatalog.instance.byId(att.sid);
      img = CachedNetworkImage(
        imageUrl: info?.stillUrl ?? '$kStickerBase${att.sid}/still.png',
        cacheManager: OfflineImageCacheManager.instance,
        fit: BoxFit.contain,
        memCacheWidth: 360,
        fadeInDuration: Duration.zero,
        placeholder: (_, _) => const SizedBox.shrink(),
        errorWidget: (_, _, _) => const Icon(Icons.image_not_supported_outlined),
      );
    } else {
      img = StorageImage(
        imageUrl: att.url,
        fit: BoxFit.contain,
        memCacheWidth: 360,
        cacheManager: ChatMediaCacheManager.instance,
        fadeInDuration: Duration.zero,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox.square(dimension: size, child: img),
    );
  }
}

/// Сторона стикера в ленте.
const double kChatStickerSize = 150;
