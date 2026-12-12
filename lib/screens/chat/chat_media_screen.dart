import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/chat_attachment.dart';
import '../../models/chat_audio_queue.dart';
import '../../models/chat_msg.dart';
import '../../services/chat/chat_media_repo.dart';
import '../../services/locale_service.dart';
import '../../services/offline/storage_usage.dart' show storageSizeLabel;
import '../../theme/profile_theme.dart';
import '../../widgets/chat/attach/album_grid.dart' show MediaTile;
import '../../widgets/chat/attach/file_bubble.dart' show fileBadgeOf;
import '../../widgets/chat/chat_haptics.dart';

typedef MediaPageFn = Future<({List<ChatMsg> items, bool more})> Function(ChatMediaTab tab, int? before);

/// «Медиа чата» — экран 9 макета: вкладки с числами, месяцы с числом и
/// объёмом, сетка в четыре колонки, «Выбрать» — удалить своё и сохранить,
/// внизу — сколько хранится на сервере и на телефоне.
class ChatMediaScreen extends StatefulWidget {
  const ChatMediaScreen({
    super.key,
    required this.myUid,
    required this.loadPage,
    this.loadCachedStats,
    this.loadStats,
    this.phoneBytes,
    this.onOpenVisual,
    this.onOpenFile,
    this.onPlay,
    this.onOpenPlace,
    this.onDelete,
    this.onSave,
    this.onStorage,
    this.scheme,
  });

  final String myUid;
  final MediaPageFn loadPage;
  final Future<ChatMediaStats?> Function()? loadCachedStats;
  final Future<ChatMediaStats?> Function()? loadStats;
  final Future<int?> Function()? phoneBytes;
  final void Function(ChatMsg msg, List<ChatAttachment> media, int index)? onOpenVisual;
  final void Function(ChatMsg msg, ChatAttachment a)? onOpenFile;

  /// Песня, аудио или голосовое.
  final void Function(ChatMsg msg)? onPlay;
  final void Function(ChatAttachment a)? onOpenPlace;
  /// Спрашивает и удаляет; true — удалено.
  final Future<bool> Function(List<ChatMsg> msgs)? onDelete;
  final Future<void> Function(List<ChatMsg> msgs)? onSave;
  final VoidCallback? onStorage;
  final ColorScheme? scheme;

  @override
  State<ChatMediaScreen> createState() => _ChatMediaScreenState();
}

class _ChatMediaScreenState extends State<ChatMediaScreen> {
  ChatMediaStats? _stats;
  int? _phone;
  ChatMediaTab _tab = ChatMediaTab.visual;
  final Map<ChatMediaTab, List<ChatMsg>> _items = {};
  final Map<ChatMediaTab, bool> _more = {};
  bool _loading = false;
  bool _selecting = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _loadStats();
    _load(reset: true);
  }

  Future<void> _loadStats() async {
    final cached = await widget.loadCachedStats?.call();
    if (cached != null && mounted) setState(() => _stats = cached);
    final fresh = await widget.loadStats?.call();
    final phone = await widget.phoneBytes?.call();
    if (!mounted) return;
    setState(() {
      _stats = fresh ?? _stats;
      _phone = phone;
    });
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    final tab = _tab;
    final have = reset ? const <ChatMsg>[] : (_items[tab] ?? const <ChatMsg>[]);
    if (!reset && _more[tab] == false) return;
    setState(() => _loading = true);
    try {
      final r = await widget.loadPage(tab, have.isEmpty ? null : have.last.ts);
      if (!mounted) return;
      setState(() {
        _items[tab] = [...have, ...r.items];
        _more[tab] = r.more;
      });
    } catch (_) {
      // Без сети — что было; повторит прокрутка или смена вкладки.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _switch(ChatMediaTab t) {
    if (t == _tab) return;
    ChatHaptics.tap();
    setState(() {
      _tab = t;
      _selected.clear();
    });
    if (_items[t] == null) _load(reset: true);
  }

  void _toggle(ChatMsg m) {
    ChatHaptics.step();
    setState(() => _selected.contains(m.id) ? _selected.remove(m.id) : _selected.add(m.id));
  }

  List<ChatMsg> get _chosen => [for (final m in _items[_tab] ?? const <ChatMsg>[]) if (_selected.contains(m.id)) m];

  String get _lang => LocaleService.instance.language.code;

  String _tabLabel(ChatMediaTab t) {
    final name = trKey(switch (t) {
      ChatMediaTab.visual => 'ca.tabVisual',
      ChatMediaTab.file => 'ca.tabFiles',
      ChatMediaTab.music => 'ca.tabSongs',
      ChatMediaTab.voice => 'ca.tabVoice',
      ChatMediaTab.places => 'ca.tabPlaces',
    });
    final n = _stats?.count(t);
    return n == null ? name : '$name $n';
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.scheme ?? Theme.of(context).colorScheme;
    final s = LocaleService.current;
    final text = TextStyle(fontFamily: ProfileTheme.bodyFont, color: cs.onSurface);
    final first = _stats?.firstMonth;
    final sub = first == null
        ? trKey('ca.mediaShared')
        : trKey('ca.mediaSince').replaceAll('{when}', _sinceLabel(first, s.cycleMonthsGenitive));
    final chosen = _chosen;
    final canDelete = chosen.isNotEmpty && chosen.every((m) => m.uid == widget.myUid);
    final canSave = chosen.isNotEmpty && _tab == ChatMediaTab.visual;

    return Theme(
      data: Theme.of(context).copyWith(colorScheme: cs),
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                child: Row(
                  children: [
                    Material(
                      color: cs.surfaceContainerHigh,
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: trKey('ca.close'),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Icon(Icons.arrow_back_rounded, color: cs.onSurface),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(trKey('ca.mediaTitle'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: ProfileTheme.displayFont,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: cs.onSurface)),
                    ),
                    Material(
                      color: _selecting ? cs.primary : cs.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          ChatHaptics.tap();
                          setState(() {
                            _selecting = !_selecting;
                            _selected.clear();
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          child: Text(trKey(_selecting ? 'ca.done' : 'ca.select'),
                              style: text.copyWith(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: _selecting ? cs.onPrimary : cs.onSurface)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                child: Text(sub, style: text.copyWith(fontSize: 13, color: cs.onSurfaceVariant)),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    for (final t in ChatMediaTab.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Material(
                          color: t == _tab ? cs.primary : cs.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(999),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => _switch(t),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                              child: Text(_tabLabel(t),
                                  style: text.copyWith(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: t == _tab ? cs.onPrimary : cs.onSurface)),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: KeyedSubtree(key: ValueKey(_tab), child: _body(cs, text)),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: _selecting
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(trKey('ca.selectedN').replaceAll('{n}', '${chosen.length}'),
                                  style: text.copyWith(fontSize: 14, fontWeight: FontWeight.w600)),
                            ),
                            if (_tab == ChatMediaTab.visual)
                              TextButton(
                                onPressed: canSave
                                    ? () async {
                                        await widget.onSave?.call(chosen);
                                        if (mounted) setState(_selected.clear);
                                      }
                                    : null,
                                child: Text(trKey('ca.save')),
                              ),
                            TextButton(
                              onPressed: canDelete
                                  ? () async {
                                      final done = await widget.onDelete?.call(chosen) ?? false;
                                      if (!mounted || !done) return;
                                      setState(() {
                                        _items[_tab]?.removeWhere((m) => _selected.contains(m.id));
                                        _selected.clear();
                                      });
                                    }
                                  : null,
                              style: TextButton.styleFrom(foregroundColor: cs.error),
                              child: Text(trKey('delete')),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
              _storageCard(cs, text),
            ],
          ),
        ),
      ),
    );
  }

  String _sinceLabel(String key, List<String> genitive) {
    final p = key.split('-');
    final y = int.tryParse(p.first) ?? 0;
    final m = p.length > 1 ? int.tryParse(p[1]) ?? 1 : 1;
    // Родительный падеж идёт с нуля: январь — [0].
    final name = m >= 1 && m <= genitive.length ? genitive[m - 1] : key;
    return '$name $y';
  }

  Widget _storageCard(ColorScheme cs, TextStyle text) {
    final server = _stats?.bytes;
    final phone = _phone;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: widget.onStorage,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(
              children: [
                Icon(Icons.cloud_done_rounded, color: cs.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        server == null
                            ? trKey('ca.storageCounting')
                            : trKey('ca.onServer').replaceAll('{size}', storageSizeLabel(server, _lang)),
                        style: text.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      if (phone != null)
                        Text(
                          trKey('ca.onPhone').replaceAll('{size}', storageSizeLabel(phone, _lang)),
                          style: text.copyWith(fontSize: 12.5, color: cs.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                if (widget.onStorage != null) Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(ColorScheme cs, TextStyle text) {
    final items = _items[_tab];
    if (items == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(trKey('ca.mediaEmpty'),
              textAlign: TextAlign.center, style: text.copyWith(fontSize: 14.5, color: cs.onSurfaceVariant)),
        ),
      );
    }
    final groups = groupByMonth(items, (m) => m.ts);
    final now = DateTime.now();
    final names = LocaleService.current.fullMonths;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 600) _load();
        return false;
      },
      child: CustomScrollView(
        slivers: [
          for (final g in groups) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
              sliver: SliverToBoxAdapter(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(monthTitle(g.month, now: now, names: names),
                          style: text.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                    ),
                    if (_stats?.month(_tab, g.month) case final MonthStat m)
                      Text(
                        m.bytes > 0 ? '${m.n} · ${storageSizeLabel(m.bytes, _lang)}' : '${m.n}',
                        style: text.copyWith(fontSize: 12.5, color: cs.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
            ),
            if (_tab == ChatMediaTab.visual)
              _grid(g.items)
            else
              SliverList.builder(itemCount: g.items.length, itemBuilder: (_, i) => _row(g.items[i], cs, text)),
          ],
          SliverToBoxAdapter(
            child: SizedBox(
              height: 40,
              child: _loading && (_more[_tab] ?? false)
                  ? const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _grid(List<ChatMsg> msgs) {
    // Плитка — каждое фото и видео, не каждое сообщение: альбом из пяти — пять плиток.
    final tiles = <({ChatMsg msg, List<ChatAttachment> media, int index})>[
      for (final m in msgs)
        for (final (i, a) in [for (final a in m.attachments) if (a.isVisual) a].indexed)
          (msg: m, media: [for (final a in m.attachments) if (a.isVisual) a], index: i),
    ];
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4, mainAxisSpacing: 3, crossAxisSpacing: 3),
        itemCount: tiles.length,
        itemBuilder: (context, k) {
          final t = tiles[k];
          final selected = _selected.contains(t.msg.id);
          const big = Radius.circular(12), small = Radius.circular(3);
          final radius = BorderRadius.only(
            topLeft: k == 0 ? big : small,
            topRight: k == 3 || (k == tiles.length - 1 && tiles.length < 4) ? big : small,
            bottomLeft: small,
            bottomRight: small,
          );
          return GestureDetector(
            key: ValueKey(t.index == 0 ? 'media-tile-${t.msg.id}' : 'media-tile-${t.msg.id}-${t.index}'),
            onTap: () => _selecting ? _toggle(t.msg) : widget.onOpenVisual?.call(t.msg, t.media, t.index),
            onLongPress: () {
              if (!_selecting) setState(() => _selecting = true);
              _toggle(t.msg);
            },
            child: LayoutBuilder(
              builder: (context, box) => AnimatedScale(
                scale: selected ? 0.9 : 1,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: radius,
                      // «Спрятать» и здесь под пеленой: снимок раскрывается
                      // только в просмотре.
                      child: MediaTile(
                          att: t.media[t.index], size: box.biggest, dpr: dpr, hidden: t.msg.attachSpoiler),
                    ),
                    if (_selecting)
                      Positioned(
                        top: 5,
                        right: 5,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: selected ? Theme.of(context).colorScheme.primary : const Color(0x40000000),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: selected ? const Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _row(ChatMsg m, ColorScheme cs, TextStyle text) {
    final a = m.attachments.isEmpty ? null : m.attachments.first;
    final audio = chatAudioOf(m);
    final selected = _selected.contains(m.id);
    final d = DateTime.fromMillisecondsSinceEpoch(m.ts);
    final date = '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';
    late final IconData icon;
    late final String title;
    var sub = date;
    var badge = '';
    switch (_tab) {
      case ChatMediaTab.file:
        icon = Icons.description_rounded;
        title = a?.name ?? '';
        badge = fileBadgeOf(title);
        if ((a?.size ?? 0) > 0) sub = '${storageSizeLabel(a!.size, _lang)} · $date';
      case ChatMediaTab.music:
        icon = Icons.music_note_rounded;
        title = (audio?.title.isNotEmpty ?? false) ? audio!.title : (audio?.name ?? '');
        if ((audio?.artist ?? '').isNotEmpty) sub = '${audio!.artist} · $date';
      case ChatMediaTab.voice:
        icon = Icons.mic_rounded;
        final sec = (m.voice?.duration.inSeconds ?? 0);
        title = '${m.name} · ${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';
      case ChatMediaTab.places:
        icon = a?.kind == ChatAttachKind.live ? Icons.near_me_rounded : Icons.location_on_rounded;
        title = (a?.title.isNotEmpty ?? false) ? a!.title : (a?.addr.isNotEmpty ?? false ? a!.addr : trKey('ca.fbPlaceBare'));
      case ChatMediaTab.visual:
        icon = Icons.photo_rounded;
        title = '';
    }
    return InkWell(
      onTap: () {
        if (_selecting) return _toggle(m);
        switch (_tab) {
          case ChatMediaTab.file:
            if (a != null) widget.onOpenFile?.call(m, a);
          case ChatMediaTab.music || ChatMediaTab.voice:
            widget.onPlay?.call(m);
          case ChatMediaTab.places:
            if (a != null) widget.onOpenPlace?.call(a);
          case ChatMediaTab.visual:
            break;
        }
      },
      onLongPress: () {
        if (!_selecting) setState(() => _selecting = true);
        _toggle(m);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? cs.primary : cs.primaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: selected
                  ? Icon(Icons.check_rounded, color: cs.onPrimary)
                  : badge.isNotEmpty
                      ? FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(badge,
                                style: text.copyWith(
                                    fontSize: 12.5, fontWeight: FontWeight.w800, color: cs.onPrimaryContainer)),
                          ),
                        )
                      : Icon(icon, color: cs.onPrimaryContainer),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600)),
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.copyWith(fontSize: 12.5, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
