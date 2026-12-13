import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../dict_strings.dart';
import '../../models/giant_tree.dart';
import '../../models/mood_entry.dart';
import '../../services/catalog_service.dart';
import '../../services/giant_tree_service.dart';
import '../app_sheet.dart';
import '../common/ambient_image.dart';

/// Выбор эмоции Ту победителем «Одной ёлки» — как лист `openEmotions` на сайте
/// игр: семь плиток, каждый в паре берёт одну, две разные; выбор партнёра
/// виден и закрыт. Картинки — из пака каталога `giant`, все семь, не только
/// выигранные.
Future<void> showGiantEmotionsSheet(BuildContext context, {required GiantTreeMe me, required String pairId, VoidCallback? onPicked}) =>
    showAppSheet<void>(
      context,
      builder: (_) => GiantEmotionsSheet(me: me, pairId: pairId, onPicked: onPicked),
    );

class GiantEmotionsSheet extends StatefulWidget {
  const GiantEmotionsSheet({super.key, required this.me, required this.pairId, this.service, this.art, this.onPicked});

  final GiantTreeMe me;
  final String pairId;

  /// Эмоция выбрана: главная перечитывает профиль, чтобы она появилась в
  /// выборе настроения без перезапуска.
  final VoidCallback? onPicked;

  /// Подмена в тестах.
  final GiantTreeService? service;

  /// Картинка эмоции вместо сетевой — для снимков без сети.
  @visibleForTesting
  final Widget Function(String emotion)? art;

  @override
  State<GiantEmotionsSheet> createState() => _GiantEmotionsSheetState();
}

class _GiantEmotionsSheetState extends State<GiantEmotionsSheet> {
  late GiantTreeMe _me = widget.me;
  bool _busy = false;
  String _error = '';

  GiantTreeService get _service => widget.service ?? GiantTreeService.instance;

  Future<void> _pick(String key) async {
    if (_busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      _busy = true;
      _error = '';
    });
    final r = await _service.pick(widget.pairId, key, _me);
    if (!mounted) return;
    if (r.me != null) {
      HapticFeedback.mediumImpact();
      setState(() {
        _me = r.me!;
        _busy = false;
      });
      widget.onPicked?.call();
      return;
    }
    // Партнёр успел раньше или выбор уже есть — показываем, как оно на сервере.
    final fresh = await _service.fetch(widget.pairId);
    if (!mounted) return;
    setState(() {
      if (fresh != null) _me = fresh;
      _busy = false;
      _error = switch (r.error) {
        'taken' => trKey('gt.emoTaken'),
        'too_late' => trKey('gt.tooLate'),
        'already' => '',
        _ => trKey('gt.err'),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pack = CatalogService.instance.rawPack(kGiantMoodPackId);
    final urls = {for (final m in pack?.moods ?? const <MoodOption>[]) m.id: m.imagePath};
    return SheetScaffold(
      title: trKey('gt.emoTitle'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(trKey('gt.emoText'), style: TextStyle(fontSize: 15, height: 1.4, color: cs.onSurfaceVariant)),
            const SizedBox(height: 16),
            LayoutBuilder(builder: (context, box) {
              // Ряды поровну во всю ширину, без «хвоста» из одной плитки
              // (правило рядов, как в Kadr): 4 и 3, на узком — 3, 2 и 2.
              const gap = 10.0;
              final perRow = box.maxWidth >= 380 ? 4 : 3;
              final rows = giantTileRows(kGiantEmotions.length, maxPerRow: perRow);
              // Картинка одного размера во всех рядах — по самому тесному ряду.
              final side = (box.maxWidth - gap * (perRow - 1)) / perRow - 16;
              var at = 0;
              return Column(
                children: [
                  for (var r = 0; r < rows.length; r++) ...[
                    if (r > 0) const SizedBox(height: gap),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < rows[r]; i++) ...[
                            if (i > 0) const SizedBox(width: gap),
                            Expanded(
                              child: Builder(builder: (_) {
                                final key = kGiantEmotions[at++];
                                return _Tile(
                                  key: Key('giant-emo-$key'),
                                  emotion: key,
                                  url: urls[key] ?? '',
                                  art: widget.art?.call(key),
                                  side: side,
                                  state: giantTileFor(key, _me),
                                  busy: _busy,
                                  onTap: () => _pick(key),
                                );
                              }),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              );
            }),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                _error,
                key: const Key('giant-emo-error'),
                style: TextStyle(color: cs.error, fontSize: 14),
              ),
            ],
            if (_me.myPick != null) ...[
              const SizedBox(height: 14),
              Text(
                trKey('gt.emoSoon'),
                key: const Key('giant-emo-soon'),
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14, height: 1.35),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(
      {super.key, required this.emotion, required this.url, this.art, required this.side, required this.state, required this.busy, required this.onTap});

  final String emotion;
  final String url;
  final Widget? art;
  final double side;
  final GiantTile state;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mine = state == GiantTile.mine;
    final dim = state == GiantTile.partner || state == GiantTile.closed;
    final label = MoodOption(id: emotion, imagePath: url, label: emotion, color: cs.primary).myLabel;
    final badge = switch (state) {
      GiantTile.mine => trKey('gt.emoMine'),
      GiantTile.partner => trKey('gt.emoPartner'),
      _ => '',
    };
    return Material(
      color: mine ? cs.primaryContainer : cs.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: mine ? BorderSide(color: cs.primary, width: 2) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: state == GiantTile.free && !busy ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
          child: Column(
            children: [
              SizedBox(
                width: side,
                height: side,
                child: Opacity(
                  opacity: dim ? 0.45 : 1,
                  child:
                      art ??
                      (url.isEmpty ? Icon(Icons.auto_awesome_rounded, color: cs.primary) : AmbientNetworkImage(url, decodeWidth: 256, fit: BoxFit.contain)),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: dim ? cs.onSurfaceVariant : (mine ? cs.onPrimaryContainer : cs.onSurface),
                ),
              ),
              if (badge.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  badge,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: mine ? cs.primary : cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
