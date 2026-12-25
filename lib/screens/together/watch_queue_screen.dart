import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/room_video.dart';
import '../../services/pb_data_service.dart';
import '../../services/watch_history_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/profile_theme.dart';
import '../../widgets/together/watch_plan_blocks.dart';

void _say(BuildContext context, String key) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(trKey(key)), behavior: SnackBarBehavior.floating),
    );

/// Спросить ссылки и положить их в конец очереди по порядку. true — легло.
///
/// Название и обложку говорит страница ролика; молчит — в списке встанет имя
/// площадки. Ждём все карточки разом: по очереди пять ссылок тянулись бы долго.
Future<bool> addLinksToQueue(BuildContext context, String groupId) async {
  final urls = await showAddToPlanSheet(context);
  if (urls == null) return false;
  final cards = await Future.wait(urls.map(PbDataService().linkPreview));
  final start = DateTime.now().millisecondsSinceEpoch / 1000;
  final saved = await Future.wait([
    for (final (i, url) in urls.indexed)
      WatchHistoryService.plan(
        groupId: groupId,
        url: url,
        title: '${cards[i]?['title'] ?? ''}'.trim(),
        thumb: switch ((roomVideoThumb(url), '${cards[i]?['image'] ?? ''}')) {
          (final known, _) when known.isNotEmpty => known,
          (_, final image) when image.startsWith('https://') => image,
          _ => '',
        },
        ord: start + i,
      ),
  ]);
  if (context.mounted) _say(context, saved.every((ok) => ok) ? 'wl.added' : 'wl.failed');
  return saved.contains(true);
}

/// Очередь пары целиком: перетащить, убрать, добавить, включить. Тот же
/// список, что вкладка «Очередь» в комнате. Возвращает ролик, который надо
/// включить; остальные комната включит следом сама.
class WatchQueueScreen extends StatefulWidget {
  const WatchQueueScreen({super.key, required this.theme, required this.groupId, this.initial});

  final AppTheme theme;
  final String groupId;

  /// Готовый список вместо запроса — для тестов.
  final List<WatchEntry>? initial;

  @override
  State<WatchQueueScreen> createState() => _WatchQueueScreenState();
}

class _WatchQueueScreenState extends State<WatchQueueScreen> {
  late List<WatchEntry> _items = widget.initial ?? const [];
  late bool _loading = widget.initial == null;

  @override
  void initState() {
    super.initState();
    if (widget.initial == null) _load();
  }

  Future<void> _load() async {
    final items = await WatchHistoryService.queue(widget.groupId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (items != null) _items = items;
    });
    if (items == null) _say(context, 'wl.failed');
  }

  /// [to] — место среди остальных строк, уже без переставляемой.
  Future<void> _move(int from, int to) async {
    if (from == to) return;
    HapticFeedback.selectionClick();
    final before = _items;
    final rest = [..._items];
    final moved = rest.removeAt(from);
    final ord = ordAt(rest, to);
    setState(() => _items = [...rest]..insert(to, moved.at(ord)));
    final ok = await WatchHistoryService.reorder(moved.id, ord);
    if (ok || !mounted) return;
    setState(() => _items = before);
    _say(context, 'wl.failed');
  }

  Future<void> _remove(WatchEntry entry) async {
    final before = _items;
    setState(() => _items = _items.where((e) => e.id != entry.id).toList());
    final ok = await WatchHistoryService.unplan(widget.groupId, entry.url);
    if (ok || !mounted) return;
    setState(() => _items = before);
    _say(context, 'wl.failed');
  }

  Future<void> _add() async {
    if (await addLinksToQueue(context, widget.groupId) && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = ProfileTheme.schemeFor(widget.theme);
    return Theme(
      data: ProfileTheme.data(cs),
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: cs.surface,
          appBar: AppBar(
            backgroundColor: cs.surface,
            title: Text(
              trKey('wl.plan'),
              style: const TextStyle(fontFamily: 'Unbounded', fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 0),
            ),
            actions: [
              IconButton(
                key: const ValueKey('queue-add'),
                onPressed: _add,
                tooltip: trKey('wl.add'),
                icon: const Icon(Icons.add_rounded),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: _body(cs),
          bottomNavigationBar: _items.isEmpty
              ? null
              : SafeArea(
                  minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton.icon(
                    key: const ValueKey('queue-play'),
                    onPressed: () => Navigator.of(context).pop(_items.first),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(trKey('wl.playAll'), textAlign: TextAlign.center),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _body(ColorScheme cs) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            trKey('wl.empty'),
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: 'Onest', fontSize: 15, height: 1.4, color: cs.onSurfaceVariant),
          ),
        ),
      );
    }
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      buildDefaultDragHandles: false,
      itemCount: _items.length,
      onReorderItem: _move,
      proxyDecorator: (child, _, _) => Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
        child: child,
      ),
      itemBuilder: (context, i) => _row(cs, i),
    );
  }

  Widget _row(ColorScheme cs, int i) {
    final entry = _items[i];
    return Material(
      key: ValueKey(entry.id),
      type: MaterialType.transparency,
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: i,
            child: SizedBox(
              key: ValueKey('queue-grip-${entry.id}'),
              width: 44,
              height: 72,
              child: Icon(Icons.drag_handle_rounded, color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.of(context).pop(entry),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(width: 92, height: 56, child: WatchThumb(url: entry.thumb)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        entry.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontFamily: 'Onest', letterSpacing: 0, fontSize: 14.5, height: 1.3, fontWeight: FontWeight.w600, color: cs.onSurface),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            key: ValueKey('queue-drop-${entry.id}'),
            onPressed: () => _remove(entry),
            tooltip: trKey('wl.remove'),
            icon: Icon(Icons.close_rounded, size: 20, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
