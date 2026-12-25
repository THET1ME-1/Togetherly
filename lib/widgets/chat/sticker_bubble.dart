import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/chat_attachment.dart';
import '../../models/chat_sticker.dart';
import '../../services/offline/media_view_cache.dart';
import '../common/ambient_image.dart';
import '../storage_image.dart';

/// Стикер в ленте чата (16.12.2026): без пузыря, как крупные эмодзи, —
/// картинка 150 точек. Наш — `still.png` набора с сервера, свой — своя
/// картинка из хранилища пары. Эффект на весь экран играет поверх ленты
/// (`StickerFxLayer`); пока он идёт, картинка спрятана — на её месте Ту
/// рисует страница. Стикер без эффекта стоит живым Ту по кругу, как в листе
/// стикеров (25.12.2026), и на касание покачивается.
class ChatStickerBubble extends StatefulWidget {
  const ChatStickerBubble({
    super.key,
    required this.att,
    this.size = kChatStickerSize,
    this.onTap,
    this.imageKey,
    this.playing,
    this.seen,
    this.plus = false,
    this.messageId = '',
  });

  final ChatAttachment att;
  final double size;
  final VoidCallback? onTap;

  /// Ключ самой картинки: по нему эффект ставит Ту точно на стикер.
  final GlobalKey? imageKey;

  /// Какое сообщение сейчас играет эффект.
  final ValueListenable<String?>? playing;

  /// Сообщения, чей эффект на этом телефоне уже показан, и есть ли
  /// Togetherly+: разовый эффект без него второй раз не играет.
  final ValueListenable<Set<String>>? seen;
  final bool plus;
  final String messageId;

  @override
  State<ChatStickerBubble> createState() => _ChatStickerBubbleState();
}

class _ChatStickerBubbleState extends State<ChatStickerBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _wig = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
  int _retry = 0;

  @override
  void dispose() {
    _wig.dispose();
    super.dispose();
  }

  /// Эффекта у стикера нет или больше нет.
  bool get _plain =>
      widget.att.fx.isEmpty ||
      (widget.att.once && !widget.plus && (widget.seen?.value.contains(widget.messageId) ?? false));

  void _tap() {
    // Без эффекта — мягкое покачивание, как в макете.
    if (_plain && !MediaQuery.of(context).disableAnimations) _wig.forward(from: 0);
    widget.onTap?.call();
  }

  /// Неподвижная картинка нашего стикера.
  Widget _still(String url) => CachedNetworkImage(
    key: ValueKey('$url#$_retry'),
    imageUrl: url,
    cacheManager: OfflineImageCacheManager.instance,
    fit: BoxFit.contain,
    memCacheWidth: 360,
    fadeInDuration: Duration.zero,
    placeholder: (_, _) => const SizedBox.shrink(),
    errorWidget: (_, _, _) {
      // Битый файл в кэше (приложение убили посреди загрузки — на диске
      // остался пустой файл, кэш считает его скачанным): выкинуть и
      // скачать заново, один раз.
      if (_retry == 0) {
        _retry = 1;
        OfflineImageCacheManager.instance.removeFile(url).whenComplete(() {
          if (mounted) setState(() {});
        });
        return const SizedBox.shrink();
      }
      return const Icon(Icons.image_not_supported_outlined);
    },
  );

  /// Живой Ту на том же месте, что картинка: рамка видео [box] шире стикера,
  /// поэтому выходит за его край. Пока видео качается и если не скачалось —
  /// картинка; первый кадр у них один.
  Widget _live(ChatStickerInfo info, Rect box) {
    final side = widget.size;
    final still = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -box.left * side,
          top: -box.top * side,
          width: side,
          height: side,
          child: _still(info.stillUrl),
        ),
      ],
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: box.left * side,
          top: box.top * side,
          width: box.width * side,
          height: box.height * side,
          child: RepaintBoundary(
            child: AmbientNetworkImage(
              info.liveUrl,
              fit: BoxFit.fill,
              decodeWidth: 360,
              placeholder: still,
              errorWidget: still,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final att = widget.att;
    final Widget img;
    if (att.sid.isNotEmpty) {
      final calm = MediaQuery.of(context).disableAnimations;
      // Список стикеров приходит и позже ленты: тогда картинка оживает.
      img = ListenableBuilder(
        listenable: Listenable.merge([StickerCatalog.instance.stickers, widget.seen, widget.playing]),
        builder: (context, _) {
          final info = StickerCatalog.instance.byId(att.sid);
          final box = info?.live;
          // Пока эффект играет, круг не заводим: после него он начнётся с
          // той позы, в которой Ту остановился.
          final busy = widget.playing?.value == widget.messageId && widget.messageId.isNotEmpty;
          if (info != null && box != null && _plain && !busy && !calm) return _live(info, box);
          return _still(info?.stillUrl ?? '$kStickerBase${att.sid}/still.png');
        },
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
    Widget body = SizedBox.square(key: widget.imageKey, dimension: widget.size, child: img);
    final playing = widget.playing;
    if (playing != null) {
      body = ValueListenableBuilder<String?>(
        valueListenable: playing,
        child: body,
        builder: (context, id, child) =>
            Opacity(opacity: id != null && id == widget.messageId ? 0 : 1, child: child),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: AnimatedBuilder(
        animation: _wig,
        child: body,
        builder: (context, child) {
          final u = _wig.value;
          if (u == 0 || u == 1) return child!;
          // Затухающее покачивание: два с половиной колебания, плавно в ноль.
          final a = 0.09 * (1 - u) * (1 - u) * math.sin(u * 5 * math.pi);
          return Transform.rotate(angle: a, alignment: Alignment.bottomCenter, child: child);
        },
      ),
    );
  }
}

/// Сторона стикера в ленте.
const double kChatStickerSize = 150;
