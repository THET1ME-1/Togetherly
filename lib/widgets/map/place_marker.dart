import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../dict_strings.dart' show trKey;
import '../../l10n/where_places_text.dart';
import '../../models/memory.dart';
import '../../models/pair_places.dart';
import '../../services/live_location_service.dart';
import '../../services/locale_service.dart';
import '../../theme/fonts.dart';
import '../storage_image.dart';

/// Метки, ленты и карточка мест воспоминаний на «Где мы» (макет «Б»,
/// https://claude.ai/artifact/AqjFKkUzQ6g6PbSy9h5tg5).

/// Сторона метки на карте и шаре.
const double kPlaceMarkerSize = 44;

/// Цвет плитки без фото: по виду записи, из контейнеров темы.
(Color, Color) placeTone(ColorScheme cs, Memory m) => switch (m.type.index % 3) {
      0 => (cs.primaryContainer, cs.onPrimaryContainer),
      1 => (cs.secondaryContainer, cs.onSecondaryContainer),
      _ => (cs.tertiaryContainer, cs.onTertiaryContainer),
    };

/// Плитка места: фото воспоминания, без фото — значок вида на цвете темы.
class PlaceThumb extends StatelessWidget {
  const PlaceThumb({super.key, required this.memory, required this.size, required this.radius, this.iconSize});

  final Memory memory;
  final double size;
  final double radius;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final url = placeCover(memory);
    final (bg, fg) = placeTone(cs, memory);
    final icon = Container(
      color: bg,
      alignment: Alignment.center,
      child: Icon(memoryTypeIcon(memory.type), color: fg, size: iconSize ?? size * .46),
    );
    final px = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: url == null
            ? icon
            : StorageImage(
                imageUrl: url,
                fit: BoxFit.cover,
                memCacheWidth: px,
                fadeInDuration: const Duration(milliseconds: 180),
                placeholder: (_, _) => icon,
                errorWidget: (_, _, _) => icon,
              ),
      ),
    );
  }
}

/// Метка на карте и шаре: плитка в белой рамке, у стопки — вторая плитка
/// за ней и число. Выбранная — крупнее, в рамке цвета темы.
class PlaceMarker extends StatelessWidget {
  const PlaceMarker({super.key, required this.cluster, required this.onTap, this.selected = false});

  final PlaceCluster cluster;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final size = selected ? kPlaceMarkerSize + 12 : kPlaceMarkerSize;
    final ring = selected ? cs.primary : cs.surface;
    Widget tile(Memory m) => Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: ring, borderRadius: BorderRadius.circular(size * .32)),
          child: PlaceThumb(memory: m, size: size - 6, radius: size * .32 - 3),
        );
    final many = cluster.count > 1;
    return Semantics(
      button: true,
      label: cluster.title ?? wpCount('memories', cluster.count),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedScale(
          scale: 1,
          duration: const Duration(milliseconds: 220),
          child: SizedBox(
            width: size + 14,
            height: size + 14,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                if (many)
                  Transform.translate(
                    offset: const Offset(5, -4),
                    child: Transform.rotate(angle: .14, child: tile(cluster.memories[1])),
                  ),
                tile(cluster.lead),
                if (many)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 24),
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: cs.surface, width: 2),
                      ),
                      child: Text('${cluster.count}',
                          style: AppFonts.onest(size: 12.5, weight: 700, color: cs.onPrimary, height: 1)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Подпись места в ленте и карточке: название из воспоминаний; рядом с
/// тобой — «Рядом с тобой»; иначе — расстояние.
String placeTitle(PlaceCluster c, LatLng? me) {
  if (me != null && c.metersFrom(me) < 25000) return trKey('wp.nearYou');
  final t = c.title;
  if (t != null) return t;
  if (me != null) return LiveLocationService.formatDistance(c.metersFrom(me));
  return wpCount('memories', c.count);
}

/// Вторая строка: «9 воспоминаний» или «1 950 км от тебя».
String placeSubtitle(PlaceCluster c, LatLng? me) {
  if (c.count > 1) return wpCount('memories', c.count);
  if (me != null) {
    return trKey('wp.fromYou').replaceAll('{d}', LiveLocationService.formatDistance(c.metersFrom(me)));
  }
  return c.memories.first.title?.trim().isNotEmpty == true ? c.memories.first.title! : '';
}

/// Карточка ленты мест под картой.
class PlaceStripCard extends StatelessWidget {
  const PlaceStripCard({super.key, required this.cluster, required this.me, required this.onTap, this.selected = false});

  final PlaceCluster cluster;
  final LatLng? me;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sub = placeSubtitle(cluster, me);
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 116,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  color: selected ? cs.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(19),
                ),
                child: PlaceThumb(memory: cluster.lead, size: 111, radius: 16.5, iconSize: 30),
              ),
              const SizedBox(height: 6),
              Text(placeTitle(cluster, me),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.onest(size: 13.5, weight: 600, color: cs.onSurface)),
              if (sub.isNotEmpty)
                Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.onest(size: 12.5, weight: 500, color: cs.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Карточка выбранного места: фото, название, место, дата, расстояние,
/// «Открыть воспоминание» и «Маршрут» поровну. В стопке — листаются
/// воспоминания этого места.
class PlaceCard extends StatefulWidget {
  const PlaceCard({
    super.key,
    required this.cluster,
    required this.me,
    required this.onOpen,
    required this.onRoute,
    required this.onClose,
    this.country,
  });

  /// Строка страны, в которой лежит место.
  final Widget? country;
  final PlaceCluster cluster;
  final LatLng? me;
  final ValueChanged<Memory>? onOpen;
  final ValueChanged<Memory> onRoute;
  final VoidCallback onClose;

  @override
  State<PlaceCard> createState() => _PlaceCardState();
}

class _PlaceCardState extends State<PlaceCard> {
  final PageController _pages = PageController();
  int _page = 0;

  @override
  void didUpdateWidget(PlaceCard old) {
    super.didUpdateWidget(old);
    if (old.cluster.key != widget.cluster.key) {
      _page = 0;
      if (_pages.hasClients) _pages.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// «14 мая 2024», по-китайски «2024年5月14日».
  String _date(DateTime d) {
    final day = LocaleService.current.dayLogDate(d);
    return LocaleService.instance.language.code == 'zh' ? '${d.year}年$day' : '$day ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = widget.cluster;
    final mem = c.memories[_page.clamp(0, c.count - 1)];
    final me = widget.me;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 96,
          child: PageView.builder(
            key: const ValueKey('place-card-pages'),
            controller: _pages,
            itemCount: c.count,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (_, i) {
              // Подписи — у каждой страницы свои: соседняя при листании не
              // должна быть пустой.
              final m = c.memories[i];
              final place = m.locationName?.trim() ?? '';
              final title = (m.title?.trim().isNotEmpty ?? false) ? m.title!.trim() : (place.isNotEmpty ? place : m.typeLabel);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PlaceThumb(memory: m, size: 96, radius: 20, iconSize: 36),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.unbounded(size: 17, weight: 700, color: cs.onSurface, height: 1.2)),
                        const SizedBox(height: 4),
                        if (place.isNotEmpty && place != title)
                          Text(place,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.onest(size: 14, weight: 500, color: cs.onSurfaceVariant)),
                        Text(_date(m.createdAt), style: AppFonts.onest(size: 14, weight: 500, color: cs.onSurfaceVariant)),
                        if (me != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Row(children: [
                              Icon(Icons.near_me_rounded, size: 16, color: cs.tertiary),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  trKey('wp.fromYou').replaceAll(
                                      '{d}', LiveLocationService.formatDistance(c.metersFrom(me))),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppFonts.onest(size: 13, weight: 600, color: cs.tertiary),
                                ),
                              ),
                            ]),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('place-card-close'),
                    tooltip: trKey('wp.close'),
                    onPressed: widget.onClose,
                    icon: Icon(Icons.close_rounded, color: cs.onSurfaceVariant),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        if (widget.country != null) ...[widget.country!, const SizedBox(height: 10)],
        Row(
          children: [
            if (widget.onOpen != null) ...[
              Expanded(
                child: FilledButton(
                  key: const ValueKey('place-card-open'),
                  onPressed: () => widget.onOpen!(mem),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: const StadiumBorder(),
                    textStyle: AppFonts.onest(size: 15, weight: 600),
                  ),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(trKey('wp.openMemory'), maxLines: 1)),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: FilledButton.tonal(
                key: const ValueKey('place-card-route'),
                onPressed: () => widget.onRoute(mem),
                // Вторая — светлая, как «Маршрут» в макете.
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder(),
                  backgroundColor: cs.surfaceContainerHigh,
                  foregroundColor: cs.onSurface,
                  textStyle: AppFonts.onest(size: 15, weight: 600),
                ),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(LocaleService.current.liveMapRoute, maxLines: 1)),
              ),
            ),
          ],
        ),
        if (c.count > 1) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  trKey('wp.ofCount').replaceAll('{n}', '${_page + 1}').replaceAll('{count}', '${c.count}'),
                  style: AppFonts.onest(size: 13.5, weight: 500, color: cs.onSurfaceVariant),
                ),
              ),
              for (var i = 0; i < c.count && i < 8; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.only(left: 4),
                  width: i == _page ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _page ? cs.primary : cs.outlineVariant,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
