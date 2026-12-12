import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../dict_strings.dart' show trKey;
import '../../services/chat/media_prep.dart';
import '../../services/chat/picked_media.dart';
import '../../services/locale_service.dart';
import '../../services/offline/storage_usage.dart' show storageSizeLabel;
import '../../theme/profile_theme.dart';
import '../../utils/photo_crop.dart';
import '../../widgets/chat/attach/photo_paint.dart';
import '../../widgets/chat/chat_haptics.dart';

/// Что решили в окне перед отправкой.
class AttachPreviewResult {
  const AttachPreviewResult({
    required this.items,
    required this.caption,
    required this.quality,
    required this.album,
    required this.spoiler,
    this.deliverAt,
  });

  final List<PickedMedia> items;
  final String caption;
  final ChatQuality quality;

  /// Одним альбомом; выкл. — каждое отдельным сообщением.
  final bool album;
  final bool spoiler;

  /// «К утру»: когда придёт партнёру (epoch-ms); null — сразу.
  final int? deliverAt;
}

/// Окно перед отправкой — экран 2 макета
/// (https://claude.ai/artifact/HnjR8qRiec9pXo9Hj5fo5K): листание выбранного,
/// номера, перестановка удержанием, обрезка, рисование, подпись, качество,
/// «Альбомом» и «Спрятать». Открывается мягко: проявление и подъём на 360 мс.
Future<AttachPreviewResult?> openAttachPreview(
  BuildContext context, {
  required List<PickedMedia> items,
  required ChatQuality quality,
  required Future<List<PickedMedia>> Function(int remaining) pickMore,
  Future<int?> Function()? pickLater,
  ColorScheme? scheme,
}) {
  final cs = scheme ?? Theme.of(context).colorScheme;
  return Navigator.of(context).push<AttachPreviewResult>(PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 360),
    reverseTransitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (_, _, _) => AttachPreviewScreen(
      initial: items,
      quality: quality,
      pickMore: pickMore,
      pickLater: pickLater,
      scheme: cs,
    ),
    transitionsBuilder: (_, anim, _, child) {
      final a = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(a),
          child: child,
        ),
      );
    },
  ));
}

class AttachPreviewScreen extends StatefulWidget {
  const AttachPreviewScreen({
    super.key,
    required this.initial,
    required this.quality,
    required this.pickMore,
    required this.scheme,
    this.pickLater,
  });

  final List<PickedMedia> initial;
  final ChatQuality quality;
  final Future<List<PickedMedia>> Function(int remaining) pickMore;

  /// Долгое нажатие «отправить» — выбрать, когда придёт («к утру»), как у
  /// текста.
  final Future<int?> Function()? pickLater;
  final ColorScheme scheme;

  @override
  State<AttachPreviewScreen> createState() => _AttachPreviewScreenState();
}

class _AttachPreviewScreenState extends State<AttachPreviewScreen> {
  static const _bg = Color(0xFF1D1416);
  static const _chip = Color(0x1FFFFFFF);

  late final List<PickedMedia> _items = [...widget.initial];
  late ChatQuality _quality = widget.quality;
  bool _album = true;
  bool _spoiler = false;
  int _page = 0;
  final _pager = PageController();
  final _caption = TextEditingController();

  @override
  void dispose() {
    _pager.dispose();
    _caption.dispose();
    super.dispose();
  }

  void _goTo(int i) {
    ChatHaptics.tap();
    _pager.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  void _remove() {
    ChatHaptics.tap();
    if (_items.length == 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _items.removeAt(_page);
      if (_page >= _items.length) _page = _items.length - 1;
    });
    _pager.jumpToPage(_page);
  }

  Future<void> _addMore() async {
    final more = await widget.pickMore(10 - _items.length);
    if (!mounted || more.isEmpty) return;
    setState(() => _items.addAll(more.take(10 - _items.length)));
  }

  Future<void> _crop() async {
    final item = _items[_page];
    final out = await cropPhoto(item.path, accentColor: widget.scheme.primary);
    if (out == null || !mounted) return;
    final size = await imageSizeOf(out);
    setState(() => _items[_page] = item.withPath(out,
        w: size.width.round(), h: size.height.round(), bytes: File(out).lengthSync()));
  }

  Future<void> _draw() async {
    final item = _items[_page];
    final out = await openPhotoPaint(context, item.path, scheme: widget.scheme);
    if (out == null || !mounted) return;
    final size = await imageSizeOf(out);
    setState(() => _items[_page] = item.withPath(out,
        w: size.width.round(), h: size.height.round(), bytes: File(out).lengthSync()));
  }

  void _send({int? deliverAt}) {
    ChatHaptics.send();
    Navigator.of(context).pop(AttachPreviewResult(
      items: List.of(_items),
      caption: _caption.text.trim(),
      quality: _quality,
      album: _items.length > 1 && _album,
      spoiler: _spoiler,
      deliverAt: deliverAt,
    ));
  }

  Future<void> _sendLater() async {
    final pick = widget.pickLater;
    if (pick == null) return;
    ChatHaptics.lift();
    final at = await pick();
    if (at != null && mounted) _send(deliverAt: at);
  }

  /// Тело карточки качества: объём при выбранном и при другом качестве.
  String _estimate() {
    final lang = LocaleService.instance.language.code;
    String size(ChatQuality q) => storageSizeLabel(estimateSelectionBytes(_items, q), lang);
    final sharp = _quality == ChatQuality.sharp;
    return trKey(sharp ? 'ca.qualitySharpBody' : 'ca.qualityEconomyBody')
        .replaceAll('{size}', size(_quality))
        .replaceAll('{other}', size(sharp ? ChatQuality.economy : ChatQuality.sharp));
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.scheme;
    final current = _items[_page.clamp(0, _items.length - 1)];
    final text = TextStyle(fontFamily: ProfileTheme.bodyFont, color: Colors.white);

    Widget roundButton(String key, IconData icon, String tip, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Material(
            color: _chip,
            shape: const CircleBorder(),
            child: IconButton(
              key: ValueKey(key),
              tooltip: tip,
              onPressed: onTap,
              icon: Icon(icon, color: Colors.white),
            ),
          ),
        );

    Widget chip(String label, IconData icon, bool on, VoidCallback onTap) => Material(
          color: on ? cs.primary : _chip,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () {
              ChatHaptics.tap();
              onTap();
            },
            child: AnimatedPadding(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: on ? cs.onPrimary : Colors.white),
                  const SizedBox(width: 6),
                  Text(label,
                      style: text.copyWith(
                          fontSize: 13.5, fontWeight: FontWeight.w600,
                          color: on ? cs.onPrimary : Colors.white)),
                ],
              ),
            ),
          ),
        );

    return Theme(
      data: Theme.of(context).copyWith(colorScheme: cs),
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                child: Row(
                  children: [
                    Material(
                      color: _chip,
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: trKey('ca.close'),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        trKey('ca.ofCount')
                            .replaceAll('{index}', '${_page + 1}')
                            .replaceAll('{count}', '${_items.length}'),
                        style: text.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (!current.isVideo) ...[
                      roundButton('attach-crop', Icons.crop_rotate_rounded, trKey('ca.crop'), _crop),
                      roundButton('attach-draw', Icons.brush_rounded, trKey('ca.draw'), _draw),
                    ],
                    roundButton('attach-delete', Icons.delete_rounded, trKey('ca.remove'), _remove),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    PageView.builder(
                      key: const ValueKey('attach-pager'),
                      controller: _pager,
                      itemCount: _items.length,
                      onPageChanged: (i) {
                        ChatHaptics.tap();
                        setState(() => _page = i);
                      },
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: ColoredBox(
                            color: const Color(0xFF2A2022),
                            child: _items[i].isVideo
                                ? _VideoPage(key: ValueKey(_items[i].path), media: _items[i])
                                : _PhotoPage(media: _items[i]),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 16,
                      right: 26,
                      child: _NumberBadge(number: _page + 1, color: cs.primary, size: 30),
                    ),
                    if (_items.length > 1)
                      Positioned(
                        left: 26,
                        bottom: 16,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0x73000000),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(trKey('ca.swipeHint'), style: text.copyWith(fontSize: 12.5)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: 68,
                child: Row(
                  children: [
                    Expanded(
                      child: ReorderableListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(14, 8, 4, 6),
                        itemCount: _items.length,
                        onReorderStart: (_) => ChatHaptics.lift(),
                        onReorderEnd: (_) => ChatHaptics.drop(),
                        proxyDecorator: (child, _, anim) => AnimatedBuilder(
                          animation: anim,
                          builder: (_, child) => Transform.scale(
                            scale: 1 + 0.1 * Curves.easeOutCubic.transform(anim.value),
                            child: child,
                          ),
                          child: Material(color: Colors.transparent, child: child),
                        ),
                        onReorder: (from, to) {
                          setState(() {
                            if (to > from) to -= 1;
                            final moved = _items.removeAt(from);
                            _items.insert(to, moved);
                            _page = to;
                          });
                          _pager.jumpToPage(_page);
                        },
                        itemBuilder: (_, i) => Padding(
                          key: ValueKey('thumb-${_items[i].path}'),
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onTap: () => _goTo(i),
                            child: _Thumb(
                              media: _items[i],
                              number: i + 1,
                              selected: i == _page,
                              accent: cs.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_items.length < 10)
                      Padding(
                        padding: const EdgeInsets.only(right: 14, top: 2),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _addMore,
                          child: CustomPaint(
                            painter: const _DashedRRect(color: Color(0x66FFFFFF), radius: 14),
                            child: SizedBox(
                            width: 54,
                            height: 54,
                            child: Tooltip(
                              message: trKey('ca.addMore'),
                              child: const Icon(Icons.add_rounded, color: Colors.white),
                            ),
                          ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_items.length > 1)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(trKey('ca.reorderHint'),
                        style: text.copyWith(fontSize: 12, color: Colors.white60)),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      chip(
                        trKey(_quality == ChatQuality.sharp ? 'ca.sharp' : 'ca.economy'),
                        _quality == ChatQuality.sharp ? Icons.hd_rounded : Icons.data_saver_on_rounded,
                        _quality == ChatQuality.sharp,
                        () => setState(() => _quality =
                            _quality == ChatQuality.sharp ? ChatQuality.economy : ChatQuality.sharp),
                      ),
                      if (_items.length > 1)
                        chip(trKey('ca.album'), Icons.grid_view_rounded, _album,
                            () => setState(() => _album = !_album)),
                      chip(trKey('ca.spoiler'), Icons.blur_on_rounded, _spoiler,
                          () => setState(() => _spoiler = !_spoiler)),
                    ],
                  ),
                ),
              ),
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: const Color(0x14FFFFFF),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trKey(_quality == ChatQuality.sharp ? 'ca.qualitySharpTitle' : 'ca.qualityEconomyTitle'),
                        style: text.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _estimate(),
                        key: const ValueKey('attach-estimate'),
                        style: text.copyWith(fontSize: 12.5, height: 1.35, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 50),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: _chip,
                          borderRadius: BorderRadius.circular(25),
                        ),
                        alignment: Alignment.centerLeft,
                        child: TextField(
                          controller: _caption,
                          minLines: 1,
                          maxLines: 4,
                          textCapitalization: TextCapitalization.sentences,
                          cursorColor: cs.primary,
                          style: text.copyWith(fontSize: 15.5),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(vertical: 14),
                            hintText: trKey(_items.length > 1 && _album ? 'ca.captionAlbum' : 'ca.caption'),
                            hintStyle: text.copyWith(fontSize: 15.5, color: Colors.white54),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _SendButton(
                        count: _items.length,
                        color: cs.primary,
                        onColor: cs.onPrimary,
                        onTap: _send,
                        onLongPress: widget.pickLater == null ? null : _sendLater),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoPage extends StatelessWidget {
  const _PhotoPage({required this.media});
  final PickedMedia media;

  @override
  Widget build(BuildContext context) {
    // Декодируем под ширину экрана, а не 12 Мп целиком: листание остаётся
    // плавным и не съедает память на десяти снимках.
    final px = (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).round();
    return Image.file(
      File(media.path),
      fit: BoxFit.contain,
      cacheWidth: px,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, sync) => AnimatedOpacity(
        opacity: sync || frame != null ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: child,
      ),
      errorBuilder: (_, _, _) => const Center(
        child: Icon(Icons.broken_image_rounded, color: Colors.white38, size: 40),
      ),
    );
  }
}

/// Видео в окне отправки: кадр с кнопкой, касание — играет прямо тут.
class _VideoPage extends StatefulWidget {
  const _VideoPage({super.key, required this.media});
  final PickedMedia media;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  VideoPlayerController? _player;

  Future<void> _toggle() async {
    ChatHaptics.tap();
    final p = _player;
    if (p == null) {
      final c = VideoPlayerController.file(File(widget.media.path));
      setState(() => _player = c);
      await c.initialize();
      await c.setLooping(true);
      if (mounted) {
        await c.play();
        setState(() {});
      }
      return;
    }
    p.value.isPlaying ? await p.pause() : await p.play();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = _player;
    final playing = p != null && p.value.isInitialized && p.value.isPlaying;
    return GestureDetector(
      onTap: _toggle,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (p != null && p.value.isInitialized)
            Center(child: AspectRatio(aspectRatio: p.value.aspectRatio, child: VideoPlayer(p)))
          else if (widget.media.thumb.isNotEmpty)
            Image.file(File(widget.media.thumb), fit: BoxFit.contain, gaplessPlayback: true),
          Center(
            child: AnimatedOpacity(
              opacity: playing ? 0 : 1,
              duration: const Duration(milliseconds: 200),
              child: Container(
                width: 60,
                height: 60,
                decoration: const BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
              ),
            ),
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: _DurationBadge(ms: widget.media.ms),
          ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.media,
    required this.number,
    required this.selected,
    required this.accent,
  });

  final PickedMedia media;
  final int number;
  final bool selected;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final src = media.isVideo ? media.thumb : media.path;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: selected ? accent : Colors.transparent, width: 2.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11.5),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (src.isNotEmpty)
              Image.file(File(src), fit: BoxFit.cover, cacheWidth: 162, gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF3A2E30)))
            else
              const ColoredBox(color: Color(0xFF3A2E30)),
            Positioned(top: 3, right: 3, child: _NumberBadge(number: number, color: accent, size: 18)),
            if (media.isVideo)
              Positioned(left: 3, bottom: 3, child: _DurationBadge(ms: media.ms, small: true)),
          ],
        ),
      ),
    );
  }
}

class _NumberBadge extends StatelessWidget {
  const _NumberBadge({required this.number, required this.color, required this.size});
  final int number;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: Container(
          key: ValueKey(number),
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: size > 20 ? 2 : 1.5),
          ),
          child: Text(
            '$number',
            style: TextStyle(
              fontFamily: ProfileTheme.bodyFont,
              fontWeight: FontWeight.w700,
              fontSize: size * 0.48,
              color: Colors.white,
              height: 1,
            ),
          ),
        ),
      );
}

class _DurationBadge extends StatelessWidget {
  const _DurationBadge({required this.ms, this.small = false});
  final int ms;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final s = (ms / 1000).round();
    final label = '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 4 : 8, vertical: small ? 1 : 3),
      decoration: BoxDecoration(
        color: const Color(0x80000000),
        borderRadius: BorderRadius.circular(small ? 6 : 9),
      ),
      child: Text(label,
          style: TextStyle(
              fontFamily: ProfileTheme.bodyFont,
              fontWeight: FontWeight.w700,
              fontSize: small ? 10.5 : 12.5,
              color: Colors.white)),
    );
  }
}

/// Пунктирная рамка плитки «Добавить ещё», как в макете.
class _DashedRRect extends CustomPainter {
  const _DashedRRect({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.75), Radius.circular(radius)));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, (d + 5).clamp(0, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRect old) => old.color != color || old.radius != radius;
}

class _SendButton extends StatefulWidget {
  const _SendButton({
    required this.count,
    required this.color,
    required this.onColor,
    required this.onTap,
    this.onLongPress,
  });
  final VoidCallback? onLongPress;
  final int count;
  final Color color;
  final Color onColor;
  final VoidCallback onTap;

  @override
  State<_SendButton> createState() => _SendButtonState();
}

class _SendButtonState extends State<_SendButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: trKey('ca.send'),
        child: GestureDetector(
          key: const ValueKey('attach-send'),
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: AnimatedScale(
            scale: _down ? 0.9 : 1,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            child: SizedBox(
              width: 50,
              height: 50,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: Icon(Icons.arrow_upward_rounded, color: widget.onColor),
                  ),
                  if (widget.count > 1)
                    Positioned(
                      top: -4,
                      right: -4,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 22),
                        height: 22,
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Text('${widget.count}',
                            style: TextStyle(
                              fontFamily: ProfileTheme.bodyFont,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: widget.color,
                            )),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
}
