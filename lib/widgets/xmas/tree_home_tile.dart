import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/xmas_text.dart';
import '../../models/xmas_tree.dart';
import '../../services/catalog_service.dart';
import '../../services/launch_calm.dart';
import '../../services/xmas_tree_service.dart';
import '../../theme/profile_theme.dart';
import 'home_half_tile.dart';
import 'tile_frost.dart';
import 'toy_boxes.dart';
import 'tree_raster.dart';
import 'tree_stage.dart';

/// Плитка ёлки на главной (декабрь): правая половина блока маскота. Крупно —
/// сколько игрушек, у пустой — круглая «+», после новой игрушки партнёра —
/// «Дима +N». Касание открывает экран наряжения.
class TreeHomeTile extends StatefulWidget {
  const TreeHomeTile({
    super.key,
    required this.groupId,
    required this.season,
    required this.myUid,
    required this.partnerName,
    required this.onOpen,
    this.height = 116,
  });

  final String groupId;
  final int season;
  final String myUid;
  final String partnerName;
  final VoidCallback onOpen;
  final double height;

  @override
  State<TreeHomeTile> createState() => _TreeHomeTileState();
}

class _TreeHomeTileState extends State<TreeHomeTile> {
  Timer? _prewarm;

  @override
  void initState() {
    super.initState();
    _bind();
    // Через 6 с на главной (запуск уже прошёл) — средняя поза вечерней ёлки
    // экрана наряжения: открытая ёлка видна сразу, а не после растра.
    // Главную в это время могут листать — тогда позже.
    _prewarm = Timer(const Duration(seconds: 6), () async {
      await LaunchCalm.instance.turn();
      if (!mounted) return;
      final size = MediaQuery.sizeOf(context);
      final tree = XmasTreeService.instance.state?.tree ?? const PairTree();
      final side = math.min(size.width * 1.56, size.height * 0.72), dpr = MediaQuery.devicePixelRatioOf(context);
      await XtTreeRaster.prewarm(tree.kind, garland: tree.garland, side: side, dpr: dpr, lit: true);
      await xtPrepareBoxes(side: side, dpr: dpr);
    });
  }

  @override
  void dispose() {
    _prewarm?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(TreeHomeTile old) {
    super.didUpdateWidget(old);
    if (old.groupId != widget.groupId || old.season != widget.season) _bind();
  }

  void _bind() {
    unawaited(CatalogService.instance.ensureXmasArt());
    unawaited(XmasTreeService.instance.bind(widget.groupId, widget.season, widget.myUid));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final svc = XmasTreeService.instance;
    return ListenableBuilder(
      listenable: svc,
      builder: (context, _) {
        final bound = svc.groupId == widget.groupId && svc.season == widget.season;
        final s = bound ? svc.state : null;
        final toys = s?.toys ?? const <TreeToy>[];
        final n = toys.length;
        final fresh = bound ? svc.newFromPartner : 0;
        final empty = s != null && n == 0;
        final fg = cs.onTertiaryContainer;
        final titleStyle = TextStyle(fontFamily: ProfileTheme.displayFont, fontSize: 14, fontWeight: FontWeight.w700, color: fg);
        final noteStyle = TextStyle(fontSize: 12, color: fg.withValues(alpha: 0.75));
        final freshStyle = TextStyle(fontSize: 12, color: fg.withValues(alpha: 0.8));
        final countStyle = TextStyle(fontFamily: ProfileTheme.displayFont, fontSize: 24, fontWeight: FontWeight.w800, height: 1, color: fg);
        // подписи слева, на 62% ширины: справа стоит ёлка
        Widget left(Widget child) => LayoutBuilder(
          builder: (context, c) => ConstrainedBox(
            constraints: BoxConstraints(maxWidth: c.maxWidth * 0.62),
            child: child,
          ),
        );
        return Semantics(
          button: true,
          label: xt('xt.tree'),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: LayoutBuilder(
              builder: (context, box) => Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: cs.tertiaryContainer)),
                  // иней под ёлкой, мимо надписей (вариант «А. Иней», 28.11.2026)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: XtTileFrost(
                        color: fg,
                        dark: ThemeData.estimateBrightnessForColor(cs.tertiaryContainer) == Brightness.dark,
                        keepOut: _textPlaces(
                          context,
                          width: box.maxWidth,
                          title: (xt('xt.tree'), titleStyle),
                          note: empty
                              ? (xt('xt.empty'), noteStyle, 0.0)
                              : fresh > 0
                              ? ('${widget.partnerName} +$fresh', freshStyle, 13.0)
                              : null,
                          count: s != null && !empty ? ('$n', countStyle, xtWord(n, 'xt.toys'), noteStyle) : null,
                          plus: empty,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: -20,
                    bottom: -4,
                    child: IgnorePointer(
                      // Неподвижная (владелец 29.11.2026: «в главном меню можно
                      // не анимированную ёлку, и лагать не будет»): качание
                      // растрировало девять поз при каждом запуске, стоящей
                      // нужна одна.
                      child: TreeStage(side: 100, tree: s?.tree ?? const PairTree(), toys: toys, still: true),
                    ),
                  ),
                  HomeHalfTile(
                    color: Colors.transparent,
                    height: widget.height,
                    onTap: widget.onOpen,
                    top: left(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(xt('xt.tree'), maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
                          if (empty)
                            Text(xt('xt.empty'), maxLines: 1, overflow: TextOverflow.ellipsis, style: noteStyle)
                          else if (fresh > 0)
                            Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text('${widget.partnerName} +$fresh', maxLines: 1, overflow: TextOverflow.ellipsis, style: freshStyle),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    bottom: empty
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
                              child: Icon(Icons.add_rounded, size: 20, color: cs.onPrimary),
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (s != null) ...[Text('$n', style: countStyle), Text(xtWord(n, 'xt.toys'), style: noteStyle)],
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Где на плитке ширины [width] лежат надписи — туда иней не заходит.
  /// Меряется теми же стилями, шрифтом телефона и раскладкой, что у самих
  /// надписей (`HomeHalfTile`: поля 12, подписи на 62% ширины, низ прижат
  /// к нижнему краю). [note] — вторая строка сверху и сдвиг текста от точки.
  List<Rect> _textPlaces(
    BuildContext context, {
    required double width,
    required (String, TextStyle) title,
    required (String, TextStyle, double)? note,
    required (String, TextStyle, String, TextStyle)? count,
    required bool plus,
  }) {
    const pad = 12.0;
    final inner = width - 2 * pad;
    final column = inner * 0.62;
    final base = DefaultTextStyle.of(context);
    final bold = MediaQuery.boldTextOf(context);
    Size measure(String text, TextStyle style, double maxWidth, {bool oneLine = true}) {
      var effective = base.style.merge(style);
      if (bold) effective = effective.merge(const TextStyle(fontWeight: FontWeight.bold));
      final tp = TextPainter(
        text: TextSpan(text: text, style: effective),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: oneLine ? 1 : null,
        ellipsis: oneLine ? '…' : null,
        locale: Localizations.maybeLocaleOf(context),
        textHeightBehavior: base.textHeightBehavior ?? DefaultTextHeightBehavior.maybeOf(context),
      )..layout(maxWidth: math.max(0, maxWidth));
      final size = tp.size;
      tp.dispose();
      return size;
    }

    final places = <Rect>[];
    final t = measure(title.$1, title.$2, column);
    places.add(Rect.fromLTWH(pad, pad, t.width, t.height));
    if (note != null) {
      final (text, style, indent) = note;
      final m = measure(text, style, column - indent);
      places.add(Rect.fromLTWH(pad, pad + t.height, indent + m.width, math.max(m.height, indent > 0 ? 8 : 0)));
    }
    final bottom = widget.height - pad;
    if (plus) places.add(Rect.fromLTWH(pad, bottom - 34, 34, 34));
    if (count != null) {
      final (number, numberStyle, word, wordStyle) = count;
      final a = measure(number, numberStyle, inner, oneLine: false);
      final b = measure(word, wordStyle, inner, oneLine: false);
      final h = a.height + b.height;
      places.add(Rect.fromLTWH(pad, bottom - h, math.max(a.width, b.width), h));
    }
    return places;
  }
}
