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
import '../../../services/locale_service.dart';
import '../../../services/offline/storage_usage.dart' show storageSizeLabel;
import '../../../theme/profile_theme.dart';
import '../../../services/offline/media_view_cache.dart' show ChatMediaCacheManager;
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
                      single: widget.items.length == 1,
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
          // Кольцо с крестиком — на каждой плитке, что ещё не ушла (как в
          // макете): видно, какая грузится сейчас, ушедшие уже чистые.
          if (widget.sending)
            for (var i = 0; i < widget.items.length; i++)
              if (!widget.items[i].isUploaded)
                Positioned.fromRect(
                  rect: layout.tiles[i].rect,
                  child: _TileSending(
                    key: ValueKey('album-cancel-$i'),
                    messageId: widget.messageId,
                    index: i,
                    count: widget.items.length,
                    onCancel: widget.onCancel,
                  ),
                ),
          // Одно видео — крупная кнопка посередине, как у плеера.
          if (!widget.sending && !_hidden && widget.items.length == 1 && widget.items.single.kind == ChatAttachKind.video)
            const Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: DecoratedBox(
                    key: ValueKey('album-play'),
                    decoration: BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle),
                    child: Padding(
                      padding: EdgeInsets.all(10),
                      child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Строка под отправляемым альбомом: «Отправляется 1 из 3 · 2,1 из 4,6 МБ»,
/// «Готовится 2 из 3», без сети — «отправится, как появится».
String albumSendingLine(AttachSendState? st, List<ChatAttachment> items, {required bool online}) {
  if (st == null) return trKey(online ? 'ca.waiting' : 'ca.offlineQueued');
  final n = '${st.index + 1}';
  final of = '${st.count}';
  if (st.phase == AttachSendPhase.preparing) {
    return trKey('ca.preparingN').replaceAll('{n}', n).replaceAll('{count}', of);
  }
  final total = items.fold<int>(0, (s, a) => s + a.size);
  final line = trKey('ca.sendingN').replaceAll('{n}', n).replaceAll('{count}', of);
  if (total <= 0) return line;
  final lang = LocaleService.instance.language.code;
  // «2,1 из 4,6 МБ»: единица — по итогу, у отправленного она та же.
  final totalLabel = storageSizeLabel(total, lang);
  final unit = totalLabel.split(' ').last;
  final done = storageSizeLabel((total * st.progress.clamp(0.0, 1.0)).round(), lang);
  final doneNum = done.endsWith(unit) ? done.substring(0, done.length - unit.length).trim() : done;
  return '$line · ${trKey('ca.bytesOf').replaceAll('{done}', doneNum).replaceAll('{total}', totalLabel)}';
}

/// Одна плитка: размытое превью → картинка поверх с проявлением.
class MediaTile extends StatelessWidget {
  const MediaTile({
    super.key,
    required this.att,
    required this.size,
    required this.dpr,
    this.hidden = false,
    this.single = false,
  });

  /// Единственное видео сообщения — плашка с весом сверху.
  final bool single;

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
              cacheManager: ChatMediaCacheManager.instance,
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
            // В узкой плитке плашка уменьшается, а не обрезается. Одно видео
            // в сообщении — плашка сверху с весом («0:42 · 14 МБ»), снизу
            // время сообщения.
            Positioned(
              left: 6,
              right: 6,
              top: single ? 6 : null,
              bottom: single ? null : 6,
              child: Align(
                alignment: single ? Alignment.topLeft : Alignment.bottomLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _DurationChip(ms: att.ms, size: single ? att.size : 0),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DurationChip extends StatelessWidget {
  const _DurationChip({required this.ms, this.size = 0});
  final int ms;

  /// Вес одиночного видео; 0 — не показывать.
  final int size;

  @override
  Widget build(BuildContext context) {
    final s = (ms / 1000).round();
    final time = '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    final label = size > 0 ? '$time · ${storageSizeLabel(size, LocaleService.instance.language.code)}' : time;
    return Container(
      padding: EdgeInsets.fromLTRB(size > 0 ? 7 : 4, 2, 7, 2),
      decoration: BoxDecoration(
        color: const Color(0x80000000),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (size <= 0) const Icon(Icons.play_arrow_rounded, size: 14, color: Colors.white),
          Text(
            label,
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

/// Кольцо отправки на плитке: доля этой плитки и крестик отмены всего
/// сообщения. Ждущие своей очереди плитки — с пустым кольцом.
class _TileSending extends StatelessWidget {
  const _TileSending({super.key, required this.messageId, required this.index, required this.count, this.onCancel});
  final String messageId;
  final int index;
  final int count;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AttachSendStatus.instance,
      builder: (context, _) {
        final st = AttachSendStatus.instance.of(messageId);
        final progress = st == null || st.phase != AttachSendPhase.uploading || index != st.index
            ? (st != null && index < st.index ? 1.0 : 0.0)
            : (st.progress * st.count - index).clamp(0.0, 1.0);
        return ColoredBox(
          color: const Color(0x33000000),
          child: Center(
            child: Semantics(
              button: true,
              label: trKey('ca.cancelSend'),
              child: GestureDetector(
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
                      width: 40,
                      height: 40,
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
