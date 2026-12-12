import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../dict_strings.dart' show trKey;
import '../../../models/album_layout.dart';
import '../../../models/chat_attachment.dart';
import '../../../services/chat/attach_send_status.dart';
import '../../../theme/profile_theme.dart';
import '../../storage_image.dart';
import '../chat_haptics.dart';

/// Альбом фото и видео в пузыре — экран 3 макета
/// (https://claude.ai/artifact/HnjR8qRiec9pXo9Hj5fo5K).
///
/// Встаёт сразу нужной формы: раскладка считается по размерам из сообщения,
/// а под каждой плиткой лежит размытое превью из того же сообщения. Картинка
/// проявляется поверх мягко — лента не прыгает, когда фото догрузилось.
/// Своя отправка показывает кольцо по настоящим байтам и крестик отмены;
/// «Спрятать» держит пелену, пока не коснёшься.
/// Рамка вокруг альбома внутри пузыря.
const double kMediaInset = 4;

/// Общий ярлык плитки и страницы просмотра для перелёта.
String chatMediaHeroTag(String messageId, int index) => 'chat-media-$messageId-$index';

class AlbumGrid extends StatefulWidget {
  const AlbumGrid({
    super.key,
    required this.messageId,
    required this.items,
    required this.width,
    required this.onOpen,
    this.spoiler = false,
    this.sending = false,
    this.onCancel,
  });

  final String messageId;

  /// Только фото и видео, в порядке альбома.
  final List<ChatAttachment> items;
  final double width;
  final ValueChanged<int> onOpen;
  final bool spoiler;

  /// Своё сообщение ещё уходит: кольцо загрузки поверх.
  final bool sending;
  final VoidCallback? onCancel;

  @override
  State<AlbumGrid> createState() => _AlbumGridState();
}

class _AlbumGridState extends State<AlbumGrid> {
  /// Раскрытые «спрятанные» альбомы за запуск: лента пересоздаёт пузыри при
  /// прокрутке, и пелена не должна возвращаться на уже раскрытое.
  static final Set<String> _revealed = {};

  bool get _hidden => widget.spoiler && !_revealed.contains(widget.messageId);

  void _tap(int i) {
    if (_hidden) {
      ChatHaptics.open();
      setState(() => _revealed.add(widget.messageId));
      return;
    }
    ChatHaptics.tap();
    widget.onOpen(i);
  }

  @override
  Widget build(BuildContext context) {
    final layout = layoutAlbum([
      for (final a in widget.items) a.aspect,
    ], widget.width);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return SizedBox.fromSize(
      size: layout.size,
      child: Stack(
        children: [
          for (var i = 0; i < widget.items.length; i++)
            Positioned.fromRect(
              rect: layout.tiles[i].rect,
              child: GestureDetector(
                key: ValueKey('album-tile-$i'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _tap(i),
                // Плитка перелетает в просмотр и обратно. Летит сама плитка:
                // снимок целиком в просмотре мог ещё не догрузиться.
                child: Hero(
                  tag: chatMediaHeroTag(widget.messageId, i),
                  flightShuttleBuilder: (_, anim, dir, from, to) => ClipRRect(
                    borderRadius: BorderRadius.lerp(layout.tiles[i].radius, BorderRadius.zero, anim.value) ??
                        BorderRadius.zero,
                    child: MediaTile(att: widget.items[i], size: layout.tiles[i].rect.size, dpr: dpr),
                  ),
                  child: ClipRRect(
                    borderRadius: layout.tiles[i].radius,
                    child: MediaTile(
                      att: widget.items[i],
                      size: layout.tiles[i].rect.size,
                      dpr: dpr,
                      hidden: _hidden,
                    ),
                  ),
                ),
              ),
            ),
          if (_hidden)
            Positioned.fill(
              child: IgnorePointer(
                // Узкий альбом с крупным шрифтом уменьшает плашку, а не режет её.
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Container(
                        key: const ValueKey('album-spoiler'),
                        padding: const EdgeInsets.fromLTRB(12, 7, 14, 7),
                        decoration: BoxDecoration(
                          color: const Color(0x66000000),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.visibility_off_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              trKey('ca.tapToShow'),
                              style: const TextStyle(
                                fontFamily: ProfileTheme.bodyFont,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (widget.sending)
            Positioned.fill(
              child: _SendingOverlay(
                messageId: widget.messageId,
                onCancel: widget.onCancel,
              ),
            ),
        ],
      ),
    );
  }
}

/// Одна плитка: размытое превью → картинка поверх с проявлением.
class MediaTile extends StatelessWidget {
  const MediaTile({
    super.key,
    required this.att,
    required this.size,
    required this.dpr,
    this.hidden = false,
  });

  final ChatAttachment att;
  final Size size;
  final double dpr;
  final bool hidden;

  /// Разжатые превью по строке base64: при прокрутке пузыри пересоздаются, и
  /// каждый раз разжимать полтора килобайта незачем.
  static final Map<String, Uint8List> _blurCache = {};

  static Uint8List? _blurBytes(String b64) {
    if (b64.isEmpty) return null;
    final hit = _blurCache[b64];
    if (hit != null) return hit;
    try {
      final bytes = base64Decode(b64);
      if (_blurCache.length > 400) _blurCache.remove(_blurCache.keys.first);
      return _blurCache[b64] = bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final blur = _blurBytes(att.blur);
    final px = (size.width * dpr).round().clamp(64, 1440);
    final isVideo = att.kind == ChatAttachKind.video;
    // Что показывать картинкой: миниатюру ленты, у фото без неё — сам снимок,
    // у неотправленного видео — кадр с телефона.
    final src = att.thumb.isNotEmpty ? att.thumb : (isVideo ? '' : att.url);
    final local =
        src.isNotEmpty && !src.startsWith('pb://') && !src.startsWith('http');

    Widget fadeIn(Widget child, int? frame, bool sync) => AnimatedOpacity(
      opacity: sync || frame != null ? 1 : 0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      child: child,
    );

    final base = blur != null
        ? ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
              sigmaX: 6,
              sigmaY: 6,
              tileMode: TileMode.clamp,
            ),
            child: Image.memory(
              blur,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              width: size.width,
              height: size.height,
              // Битое превью — просто тон плитки, а не ошибка в журнале.
              errorBuilder: (_, _, _) =>
                  ColoredBox(color: cs.surfaceContainerHighest),
            ),
          )
        : ColoredBox(color: cs.surfaceContainerHighest);

    Widget? picture;
    if (!hidden && src.isNotEmpty) {
      picture = local
          ? Image.file(
              File(src),
              fit: BoxFit.cover,
              cacheWidth: px,
              gaplessPlayback: true,
              width: size.width,
              height: size.height,
              frameBuilder: (_, child, frame, sync) =>
                  fadeIn(child, frame, sync),
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            )
          : StorageImage(
              imageUrl: src,
              fit: BoxFit.cover,
              width: size.width,
              height: size.height,
              memCacheWidth: px,
              fadeInDuration: const Duration(milliseconds: 260),
              placeholder: (_, _) => const SizedBox.shrink(),
              errorWidget: (_, _, _) => const SizedBox.shrink(),
            );
    }

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Под пеленой «Спрятать» — то же превью, но размытое сильнее.
          if (hidden && blur != null)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 16,
                sigmaY: 16,
                tileMode: TileMode.clamp,
              ),
              child: Image.memory(
                blur,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    ColoredBox(color: cs.surfaceContainerHighest),
              ),
            )
          else
            base,
          ?picture,
          if (isVideo)
            // В узкой плитке плашка уменьшается, а не обрезается.
            Positioned(
              left: 6,
              right: 6,
              bottom: 6,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: FittedBox(fit: BoxFit.scaleDown, child: _DurationChip(ms: att.ms)),
              ),
            ),
        ],
      ),
    );
  }
}

class _DurationChip extends StatelessWidget {
  const _DurationChip({required this.ms});
  final int ms;

  @override
  Widget build(BuildContext context) {
    final s = (ms / 1000).round();
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 2, 7, 2),
      decoration: BoxDecoration(
        color: const Color(0x80000000),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.play_arrow_rounded, size: 14, color: Colors.white),
          Text(
            '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
            style: const TextStyle(
              fontFamily: ProfileTheme.bodyFont,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

/// Кольцо отправки поверх альбома: доля всей отправки, «1 из 3» и крестик.
class _SendingOverlay extends StatelessWidget {
  const _SendingOverlay({required this.messageId, this.onCancel});
  final String messageId;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AttachSendStatus.instance,
      builder: (context, _) {
        final st = AttachSendStatus.instance.of(messageId);
        final progress = st?.progress ?? 0;
        return ColoredBox(
          color: const Color(0x33000000),
          child: Center(
            child: Semantics(
              button: true,
              label: trKey('ca.cancelSend'),
              child: GestureDetector(
                key: const ValueKey('album-cancel'),
                onTap: () {
                  ChatHaptics.cancel();
                  onCancel?.call();
                },
                child: TweenAnimationBuilder<double>(
                  // Доля приезжает рывками — кольцо догоняет её плавно.
                  tween: Tween(end: progress),
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, _) => CustomPaint(
                    painter: _RingPainter(v),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: const BoxDecoration(
                        color: Color(0x73000000),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(3);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0x40FFFFFF),
    );
    if (progress <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}
