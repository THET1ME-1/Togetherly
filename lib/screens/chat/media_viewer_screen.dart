import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/chat_attachment.dart';
import '../../models/memory_media.dart';
import '../../services/media_save_queue.dart';
import '../../services/media_share.dart';
import '../../services/network/server_route.dart';
import '../../services/offline/media_view_cache.dart' show ChatMediaCacheManager;
import '../../services/pb_media_service.dart';
import '../../theme/profile_theme.dart';
import '../../widgets/chat/attach/album_grid.dart' show MediaTile, chatMediaHeroTag;
import '../../widgets/app_sheet.dart' show showModalSheet;
import '../../widgets/chat/chat_haptics.dart';
import '../../widgets/common/fit_text.dart' show fitFactor;
import '../../widgets/memory_save/save_flow.dart';
import '../../widgets/storage_image.dart';

/// Просмотр фото и видео из чата — экран 8 макета: листание альбома, щипок и
/// двойное касание приближают к точке, смахивание вниз закрывает, внизу
/// полоска альбома, подпись и «Ответить», «Сохранить», «В воспоминания»,
/// «Поделиться». Своё можно удалить из меню.
Future<void> openChatMediaViewer(
  BuildContext context, {
  required String messageId,
  required List<ChatAttachment> items,
  required int index,
  required String author,
  required DateTime at,
  String caption = '',
  bool mine = false,
  VoidCallback? onReply,
  VoidCallback? onDelete,
  Future<bool> Function(ChatAttachment a)? onToMemory,
  VoidCallback? onShowInChat,
}) {
  ChatHaptics.open();
  return Navigator.of(context).push<void>(PageRouteBuilder(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => MediaViewerScreen(
      messageId: messageId,
      items: items,
      index: index,
      author: author,
      at: at,
      caption: caption,
      mine: mine,
      onReply: onReply,
      onDelete: onDelete,
      onToMemory: onToMemory,
      onShowInChat: onShowInChat,
    ),
    transitionsBuilder: (_, anim, _, child) =>
        FadeTransition(opacity: CurvedAnimation(parent: anim, curve: Curves.easeOutCubic), child: child),
  ));
}

/// «вчера в 20:41», «сегодня в 9:05», «12.12 в 20:41».
String viewerWhen(DateTime at, DateTime now) {
  final t = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return trKey('ca.todayAt').replaceAll('{t}', t);
  if (diff == 1) return trKey('ca.yesterdayAt').replaceAll('{t}', t);
  final d = '${at.day.toString().padLeft(2, '0')}.${at.month.toString().padLeft(2, '0')}';
  return trKey('chatDateAt').replaceAll('{d}', d).replaceAll('{t}', t);
}

class MediaViewerScreen extends StatefulWidget {
  const MediaViewerScreen({
    super.key,
    required this.messageId,
    required this.items,
    required this.index,
    required this.author,
    required this.at,
    this.caption = '',
    this.mine = false,
    this.onReply,
    this.onDelete,
    this.onToMemory,
    this.onShowInChat,
  });

  /// «Показать в чате» — прокрутить ленту к сообщению.
  final VoidCallback? onShowInChat;

  final String messageId;
  final List<ChatAttachment> items;
  final int index;
  final String author;
  final DateTime at;
  final String caption;
  final bool mine;
  final VoidCallback? onReply;
  final VoidCallback? onDelete;
  final Future<bool> Function(ChatAttachment a)? onToMemory;

  @override
  State<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends State<MediaViewerScreen> with SingleTickerProviderStateMixin {
  static const _bg = Color(0xFF120C0D);
  late final PageController _pager = PageController(initialPage: widget.index);
  late int _page = widget.index;

  /// Подсказка жестов видна первые три секунды.
  bool _hint = true;
  Timer? _hintTimer;

  @override
  void initState() {
    super.initState();
    _hintTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _hint = false);
    });
  }

  /// Смахивание вниз: сдвиг страницы, по нему тускнеет фон.
  /// Сдвиг смахивания. Отдельным уведомителем: на каждое движение пальца
  /// перерисовываются только сдвиг, фон и прозрачность шапки, а не весь
  /// экран со страницами.
  final ValueNotifier<double> _drag = ValueNotifier(0);
  bool _zoomed = false;
  Offset? _down;
  bool _dragging = false;

  /// Пальцы на экране: смахивание — только одним, второй палец — это щипок.
  final Set<int> _pointers = {};
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 220))
    ..addListener(() => _drag.value = _dragFrom * (1 - Curves.easeOutCubic.transform(_back.value)));
  double _dragFrom = 0;

  @override
  void dispose() {
    _hintTimer?.cancel();
    _pager.dispose();
    _back.dispose();
    _drag.dispose();
    super.dispose();
  }

  ChatAttachment get _current => widget.items[_page];

  void _close() {
    ChatHaptics.close();
    Navigator.of(context).pop();
  }

  // Смахивание ловится сырыми касаниями, а не детектором: детектор спорил бы
  // за жест со щипком и листанием. При приближении — выключено.
  void _pointerDown(PointerDownEvent e) {
    _pointers.add(e.pointer);
    // Второй палец — щипок: смахивание отменяется, снимок встаёт на место.
    if (_pointers.length > 1) {
      _cancelDrag();
      return;
    }
    if (_zoomed) return;
    _down = e.position;
  }

  void _cancelDrag() {
    final was = _dragging;
    _down = null;
    _dragging = false;
    if (was) setState(() {});
    if (_drag.value != 0) {
      _dragFrom = _drag.value;
      _back.forward(from: 0);
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    final d = _down;
    if (d == null || _zoomed || _pointers.length != 1) return;
    final delta = e.position - d;
    if (!_dragging) {
      if (delta.dy.abs() > 14 && delta.dy.abs() > delta.dx.abs() * 1.4) {
        // Листание на время смахивания выключено — один раз, не на каждом кадре.
        setState(() => _dragging = true);
      } else {
        return;
      }
    }
    _drag.value = delta.dy;
  }

  void _pointerUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    final was = _dragging;
    if (_pointers.isNotEmpty) return;
    _down = null;
    if (!was) return;
    setState(() => _dragging = false);
    if (_drag.value.abs() > 110) {
      _close();
      return;
    }
    _dragFrom = _drag.value;
    _back.forward(from: 0);
  }

  Future<void> _save() async {
    ChatHaptics.tap();
    final a = _current;
    await saveToGallery(
      context,
      title: widget.author,
      items: [
        SaveItem(
          memoryId: 'chat_${widget.messageId}',
          takenAt: widget.at,
          file: MediaFile(ref: a.url, kind: a.kind == ChatAttachKind.video ? SaveKind.video : SaveKind.photo, index: _page),
        ),
      ],
    );
  }

  Future<void> _share() async {
    ChatHaptics.tap();
    final a = _current;
    await shareMemoryMedia(
      context,
      files: [MediaFile(ref: a.url, kind: a.kind == ChatAttachKind.video ? SaveKind.video : SaveKind.photo, index: _page)],
      takenAt: widget.at,
    );
  }

  Future<void> _toMemory() async {
    final f = widget.onToMemory;
    if (f == null) return;
    ChatHaptics.tap();
    final ok = await f(_current);
    if (!mounted) return;
    if (ok) ChatHaptics.send();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(trKey(ok ? 'ca.toMemoryDone' : 'ca.toMemoryFailed')),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ));
  }

  /// «⋮»: показать сообщение в чате; у своего — ещё «Удалить».
  Future<void> _more() async {
    ChatHaptics.tap();
    const white = TextStyle(color: Colors.white);
    final pick = await showModalSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF231A1C),
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onShowInChat != null)
              ListTile(
                leading: const Icon(Icons.chat_bubble_rounded, color: Colors.white),
                title: Text(trKey('ca.showInChat'), style: white),
                onTap: () => Navigator.of(ctx).pop('show'),
              ),
            if (widget.mine && widget.onDelete != null)
              ListTile(
                leading: const Icon(Icons.delete_rounded, color: Color(0xFFFFB4AB)),
                title: Text(trKey('delete'), style: const TextStyle(color: Color(0xFFFFB4AB))),
                onTap: () => Navigator.of(ctx).pop('delete'),
              ),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) return;
    Navigator.of(context).pop();
    if (pick == 'delete') widget.onDelete?.call();
    if (pick == 'show') widget.onShowInChat?.call();
  }

  @override
  Widget build(BuildContext context) {
    final text = TextStyle(fontFamily: ProfileTheme.bodyFont, color: Colors.white);
    final many = widget.items.length > 1;
    final counter = many
        ? trKey('ca.ofCount')
            .replaceAll('{index}', '${_page + 1}')
            .replaceAll('{count}', '${widget.items.length}')
        : '';
    final when = viewerWhen(widget.at, DateTime.now());

    // Действия — M3-панель (12.12.2026, владелец: «кнопки не в материал
    // стиле»): плашка цвета круглых кнопок шапки, четыре пункта поровну,
    // значок в пилюле-индикаторе 56×32, подпись под ним. Главное действие —
    // «В воспоминания» — с залитой пилюлей, как выбранный пункт панели.
    const accent = Color(0xFFFFB3BB), onAccent = Color(0xFF5A1A27);
    // Подписи одного кегля на весь ряд: его подбирает самая длинная
    // («В воспоминания»), иначе она одна выходила мельче соседей.
    const labelKeys = ['ca.reply', 'ca.save', 'ca.toMemory', 'ca.share'];
    final labelStyle = text.copyWith(fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: .2);
    final scaler = MediaQuery.textScalerOf(context);
    final itemWidth = (MediaQuery.sizeOf(context).width - 24 - 8) / 4 - 8;
    final labelK = labelKeys.map((k) => fitFactor(trKey(k), labelStyle, itemWidth, scaler: scaler, minScale: .6)).reduce(math.min);
    final label = labelStyle.copyWith(fontSize: 12 * labelK);
    Widget action(IconData icon, String key, VoidCallback onTap, {bool main = false}) => Expanded(
          child: Semantics(
            button: true,
            label: trKey(key),
            child: ExcludeSemantics(
              child: InkWell(
                key: ValueKey('viewer-$key'),
                borderRadius: BorderRadius.circular(20),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 56,
                        height: 32,
                        decoration: BoxDecoration(
                          color: main ? accent : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(icon, size: 22, color: main ? onAccent : Colors.white),
                      ),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(trKey(key), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: label),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

    // Шапка и низ тают при смахивании — перерисовывается только прозрачность.
    Widget fading(Widget child) => ValueListenableBuilder<double>(
          valueListenable: _drag,
          builder: (_, d, c) => Opacity(opacity: (1 - d.abs() / 120).clamp(0.0, 1.0), child: c),
          child: child,
        );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
       children: [
        Positioned.fill(
          child: ValueListenableBuilder<double>(
            valueListenable: _drag,
            builder: (_, d, _) => ColoredBox(color: _bg.withValues(alpha: (1 - d.abs() / 400).clamp(0.0, 1.0))),
          ),
        ),
        SafeArea(
        child: Column(
          children: [
            fading(
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Row(
                  children: [
                    _Round(icon: Icons.arrow_back_rounded, tip: trKey('ca.close'), onTap: _close),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700)),
                          Text(counter.isEmpty ? when : '$when · $counter',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.copyWith(fontSize: 12.5, color: Colors.white70)),
                        ],
                      ),
                    ),
                    if (widget.onShowInChat != null || (widget.mine && widget.onDelete != null))
                      _Round(
                          key: const ValueKey('viewer-more'),
                          icon: Icons.more_vert_rounded,
                          tip: trKey('ca.more'),
                          onTap: _more),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Listener(
                onPointerDown: _pointerDown,
                onPointerMove: _pointerMove,
                onPointerUp: _pointerUp,
                onPointerCancel: _pointerUp,
                child: ValueListenableBuilder<double>(
                  valueListenable: _drag,
                  builder: (_, d, c) => Transform.translate(offset: Offset(0, d), child: c),
                  child: Stack(
                   children: [
                    Positioned.fill(child: PageView.builder(
                    key: const ValueKey('viewer-pager'),
                    controller: _pager,
                    physics: _zoomed || _dragging ? const NeverScrollableScrollPhysics() : null,
                    itemCount: widget.items.length,
                    onPageChanged: (i) {
                      ChatHaptics.tap();
                      setState(() {
                        _page = i;
                        _zoomed = false;
                      });
                    },
                    itemBuilder: (_, i) {
                      final a = widget.items[i];
                      return a.kind == ChatAttachKind.video
                          ? _VideoPage(att: a, active: i == _page)
                          : _PhotoPage(
                              att: a,
                              heroTag: chatMediaHeroTag(widget.messageId, i),
                              onZoom: (z) {
                                if (z != _zoomed) setState(() => _zoomed = z);
                              },
                            );
                    },
                  )),
                    // Подсказка жестов — первые секунды, потом тихо уходит.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 12,
                      child: IgnorePointer(
                        child: Center(
                          child: AnimatedOpacity(
                            opacity: _hint ? 1 : 0,
                            duration: const Duration(milliseconds: 400),
                            curve: Curves.easeOutCubic,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0x73000000),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(trKey('ca.viewerHint'), style: text.copyWith(fontSize: 12)),
                            ),
                          ),
                        ),
                      ),
                    ),
                   ],
                  ),
                ),
              ),
            ),
            fading(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (many)
                    SizedBox(
                      height: 56,
                      child: Center(
                        child: ListView.separated(
                          shrinkWrap: true,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          itemCount: widget.items.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 6),
                          itemBuilder: (_, i) => GestureDetector(
                            key: ValueKey('viewer-thumb-$i'),
                            onTap: () {
                              ChatHaptics.tap();
                              _pager.animateToPage(i,
                                  duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
                            },
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 200),
                              opacity: i == _page ? 1 : 0.55,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: i == _page ? Colors.white : Colors.transparent, width: 2),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: MediaTile(
                                    att: widget.items[i],
                                    size: const Size(40, 40),
                                    dpr: MediaQuery.devicePixelRatioOf(context),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (widget.caption.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.18),
                          child: SingleChildScrollView(
                            child: Text(widget.caption, style: text.copyWith(fontSize: 15, height: 1.4)),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    child: Material(
                      color: const Color(0x1FFFFFFF),
                      borderRadius: BorderRadius.circular(28),
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Row(
                          children: [
                            action(Icons.reply_rounded, 'ca.reply', () {
                              ChatHaptics.tap();
                              Navigator.of(context).pop();
                              widget.onReply?.call();
                            }),
                            action(Icons.download_rounded, 'ca.save', _save),
                            action(Icons.auto_stories_rounded, 'ca.toMemory', _toMemory, main: true),
                            action(Icons.share_rounded, 'ca.share', _share),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
       ],
      ),
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({super.key, required this.icon, required this.tip, required this.onTap});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0x1FFFFFFF),
        shape: const CircleBorder(),
        child: IconButton(tooltip: tip, onPressed: onTap, icon: Icon(icon, color: Colors.white)),
      );
}

/// Фото: приближение щипком и двойным касанием к точке касания.
class _PhotoPage extends StatefulWidget {
  const _PhotoPage({required this.att, required this.heroTag, required this.onZoom});
  final ChatAttachment att;
  final String heroTag;
  final ValueChanged<bool> onZoom;

  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> with SingleTickerProviderStateMixin {
  final _tc = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  Animation<Matrix4>? _to;
  Offset _tapAt = Offset.zero;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      final to = _to;
      if (to != null) _tc.value = to.value;
    });
    _tc.addListener(() => widget.onZoom(_tc.value.getMaxScaleOnAxis() > 1.01));
  }

  @override
  void dispose() {
    _anim.dispose();
    _tc.dispose();
    super.dispose();
  }

  void _doubleTap() {
    ChatHaptics.tap();
    final zoomed = _tc.value.getMaxScaleOnAxis() > 1.01;
    const s = 2.6;
    final end = zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(-_tapAt.dx * (s - 1), -_tapAt.dy * (s - 1), 0, 1)
          ..scaleByDouble(s, s, 1, 1));
    _to = Matrix4Tween(begin: _tc.value, end: end).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.att;
    final px = (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).round();
    final local = !a.isUploaded && a.url.isNotEmpty;
    // Пока грузится снимок целиком, виден его же кадр ленты — без мигания.
    final under = MediaTile(att: a, size: MediaQuery.sizeOf(context), dpr: 1);
    final full = local
        ? Image.file(File(a.url), fit: BoxFit.contain, cacheWidth: px, gaplessPlayback: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink())
        : StorageImage(
            imageUrl: a.url,
            cacheManager: ChatMediaCacheManager.instance,
            fit: BoxFit.contain,
            memCacheWidth: px,
            fadeInDuration: const Duration(milliseconds: 200),
            placeholder: (_, _) => const SizedBox.shrink(),
            errorWidget: (_, _, _) => const SizedBox.shrink(),
          );
    return GestureDetector(
      onDoubleTapDown: (d) => _tapAt = d.localPosition,
      onDoubleTap: _doubleTap,
      child: InteractiveViewer(
        transformationController: _tc,
        minScale: 1,
        maxScale: 5,
        child: Center(
          child: AspectRatio(
            aspectRatio: a.aspect,
            child: Hero(
              tag: widget.heroTag,
              child: Stack(fit: StackFit.expand, children: [under, full]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Видео: играет само, пока страница на экране; касание — пауза.
class _VideoPage extends StatefulWidget {
  const _VideoPage({required this.att, required this.active});
  final ChatAttachment att;
  final bool active;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  VideoPlayerController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(_VideoPage old) {
    super.didUpdateWidget(old);
    if (widget.active && _c == null) _start();
    if (!widget.active) _c?.pause();
  }

  Future<void> _start() async {
    final a = widget.att;
    try {
      VideoPlayerController c;
      // Скачано заранее («Скачивать сразу») — играем с диска, без сети.
      final cached = a.isUploaded
          ? await ChatMediaCacheManager.instance.getFileFromCache(a.url).catchError((_) => null)
          : null;
      if (cached != null && cached.file.existsSync()) {
        c = VideoPlayerController.file(File(cached.file.path));
      } else if (a.isUploaded) {
        final src = await PbMediaService.instance.resolveUrlAuthed(a.url);
        if (src == null || src.isEmpty) throw StateError('нет адреса');
        c = VideoPlayerController.networkUrl(Uri.parse(ServerRoute.instance.forNative(src)));
      } else {
        c = VideoPlayerController.file(File(a.url));
      }
      if (!mounted) return;
      setState(() => _c = c);
      await c.initialize();
      await c.setLooping(true);
      if (mounted && widget.active) await c.play();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ready = c != null && c.value.isInitialized;
    return GestureDetector(
      onTap: ready
          ? () {
              ChatHaptics.tap();
              c.value.isPlaying ? c.pause() : c.play();
              setState(() {});
            }
          : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: ready ? c.value.aspectRatio : widget.att.aspect,
              child: ready ? VideoPlayer(c) : MediaTile(att: widget.att, size: MediaQuery.sizeOf(context), dpr: 1),
            ),
          ),
          if (!ready && !_failed) const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5)),
          if (_failed) const Center(child: Icon(Icons.error_outline_rounded, color: Colors.white54, size: 40)),
          if (ready)
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: c,
              builder: (_, v, _) => AnimatedOpacity(
                opacity: v.isPlaying ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                child: const Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle),
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
                    ),
                  ),
                ),
              ),
            ),
          if (ready)
            Positioned(
              left: 16,
              right: 16,
              bottom: 8,
              child: VideoProgressIndicator(
                c,
                allowScrubbing: true,
                colors: const VideoProgressColors(
                  playedColor: Colors.white,
                  bufferedColor: Colors.white38,
                  backgroundColor: Colors.white12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
