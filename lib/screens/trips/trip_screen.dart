import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/trips_text.dart';
import '../../models/memory.dart';
import '../../models/trip.dart';
import '../../services/locale_service.dart';
import '../../services/trip_shelf.dart';
import '../../theme/fonts.dart';
import '../../widgets/map/place_marker.dart' show PlaceThumb;
import '../../widgets/trips/trip_stamp.dart';
import 'trip_form_screen.dart';
import 'trip_memories_screen.dart';
import 'trip_scope.dart';

/// Поездка: марка, даты, заметка и воспоминания по дням.
class TripScreen extends StatelessWidget {
  const TripScreen({super.key, required this.scope, required this.tripId, this.fresh = false});

  final TripScope scope;
  final String tripId;

  /// Только что записана — штемпель ставится на глазах.
  final bool fresh;

  /// Экран поездки. [fresh] — после «Сохранить».
  static Future<void> open(BuildContext context, TripScope scope, String id, {bool fresh = false}) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => TripScreen(scope: scope, tripId: id, fresh: fresh)));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: scope.service,
        builder: (context, _) {
          final shelf = scope.shelf();
          final t = shelf.book.trips[tripId];
          final cs = scope.theme.colorScheme;
          return Theme(
            data: scope.theme,
            child: Scaffold(
              backgroundColor: cs.surface,
              body: SafeArea(
                bottom: false,
                child: t == null
                    // Поездку удалил партнёр.
                    ? const Align(alignment: Alignment.topCenter, child: TripTopBar(title: ''))
                    : _content(context, cs, shelf, t),
              ),
            ),
          );
        },
      );

  Widget _content(BuildContext context, ColorScheme cs, TripShelf shelf, Trip t) {
    final kit = scope.kit();
    final list = shelf.inside(t);
    final n = shelf.book.numberOf(t);
    final range = tripRange(t);
    return CustomScrollView(
      key: const ValueKey('trip-screen'),
      slivers: [
        SliverToBoxAdapter(
          child: TripTopBar(
            title: '',
            action: TripRoundButton(
              key: const ValueKey('trip-edit'),
              icon: Icons.edit_rounded,
              tooltip: tr('edit'),
              onTap: () async {
                HapticFeedback.selectionClick();
                final nav = Navigator.of(context);
                final got = await nav.push<Object>(
                    MaterialPageRoute(builder: (_) => TripFormScreen(scope: scope, existing: t)));
                if (identical(got, kTripDeleted) && nav.mounted) nav.pop();
              },
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 6, 16, 28 + MediaQuery.paddingOf(context).bottom),
          sliver: SliverList.list(
            children: [
              Center(child: _Stamped(fresh: fresh, child: Hero(tag: 'trip-$tripId', child: scope.stamp(t, shelf, 188)))),
              const SizedBox(height: 18),
              Text(tripTitle(t, kit),
                  textAlign: TextAlign.center,
                  style: AppFonts.unbounded(size: 23, weight: 700, height: 1.18, color: cs.onSurface)),
              if (range.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(range,
                    textAlign: TextAlign.center, style: AppFonts.onest(size: 15.5, weight: 500, color: cs.onSurfaceVariant)),
              ],
              const SizedBox(height: 8),
              Center(child: TripWho(trip: t, kit: kit)),
              const SizedBox(height: 14),
              _numbers(cs, [
                if (n > 0) (tripOrdinal(n), tr('trip').toLowerCase()),
                if (t.days > 0) _split(trCount('days', t.days)),
                if (list.isNotEmpty) _split(trCount('mem', list.length)),
              ]),
              if (t.note.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(24)),
                  child: Text(t.note, style: AppFonts.onest(size: 15.5, weight: 500, height: 1.4, color: cs.onSurface)),
                ),
              ],
              for (final d in _daysOf(t, list)) _day(context, cs, t, d),
              const SizedBox(height: 20),
              FilledButton.tonalIcon(
                key: const ValueKey('trip-add-memories'),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => TripMemoriesScreen(scope: scope, tripId: tripId)));
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  shape: const StadiumBorder(),
                  backgroundColor: cs.surfaceContainerHigh,
                  foregroundColor: cs.onSurface,
                  textStyle: AppFonts.onest(size: 15.5, weight: 700),
                ),
                icon: const Icon(Icons.add_photo_alternate_rounded, size: 22),
                label: Text(tr('addMem')),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// «8 воспоминаний» → число крупно, слово под ним.
  (String, String) _split(String s) {
    final m = RegExp(r'\d+').firstMatch(s);
    return m == null ? (s, '') : (m[0]!, s.replaceFirst(m[0]!, '').trim());
  }

  Widget _numbers(ColorScheme cs, List<(String, String)> items) => items.isEmpty
      ? const SizedBox.shrink()
      : Row(
          children: [
            for (final (i, it) in items.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 6),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainer,
                    borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(i == 0 ? 28 : 20), right: Radius.circular(i == items.length - 1 ? 28 : 20)),
                  ),
                  child: Column(
                    children: [
                      FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(it.$1, style: AppFonts.unbounded(size: 22, weight: 700, height: 1.1, color: cs.onSurface))),
                      const SizedBox(height: 5),
                      FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(it.$2, style: AppFonts.onest(size: 13.5, weight: 600, color: cs.onSurfaceVariant))),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );

  /// Дни с записями; переложенное руками из других дней — в конце.
  List<(DateTime?, List<Memory>)> _daysOf(Trip t, List<Memory> list) {
    final days = <DateTime, List<Memory>>{};
    final other = <Memory>[];
    for (final m in list) {
      final d = dayOnly(m.createdAt);
      final inside = t.start == null || (!d.isBefore(t.start!) && !d.isAfter(t.end!));
      inside ? (days[d] ??= []).add(m) : other.add(m);
    }
    return [
      for (final e in days.entries) (e.key, e.value),
      if (other.isNotEmpty) (null, other),
    ];
  }

  Widget _day(BuildContext context, ColorScheme cs, Trip t, (DateTime?, List<Memory>) d) {
    final (day, list) = d;
    final words = [
      for (final m in list)
        if (m.title?.trim().isNotEmpty ?? false) m.title!.trim(),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 62,
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
            decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(20)),
            child: day == null
                ? Text(tr('otherDays'),
                    textAlign: TextAlign.center,
                    style: AppFonts.onest(size: 13, weight: 600, height: 1.2, color: cs.onSurfaceVariant))
                : Column(
                    children: [
                      Text('${day.day}', style: AppFonts.unbounded(size: 22, weight: 700, height: 1.1, color: cs.onSurface)),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          // Без точных дат записи могут быть из разных лет.
                          t.exact == TripExact.day
                              ? '${monthShort(day.month)}, ${LocaleService.current.shortWeekdays[day.weekday - 1].toLowerCase()}'
                              : '${monthShort(day.month)} ${day.year}',
                          style: AppFonts.onest(size: 12.5, weight: 600, color: cs.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _photos(list),
                if (words.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text(words.join(', '), style: AppFonts.onest(size: 15, weight: 500, height: 1.35, color: cs.onSurface)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Одна запись — во всю ширину, две — поровну, дальше строками по две-три.
  Widget _photos(List<Memory> list) => LayoutBuilder(builder: (context, box) {
        const gap = 4.0;
        final rows = <List<Memory>>[];
        var i = 0;
        if (list.length.isOdd && list.length != 5) rows.add([list[i++]]);
        while (i < list.length) {
          final left = list.length - i;
          final take = left == 3 || left > 4 ? 3 : 2;
          rows.add(list.sublist(i, i + take > list.length ? list.length : i + take));
          i += rows.last.length;
        }
        return Column(
          children: [
            for (final (r, row) in rows.indexed)
              Padding(
                padding: EdgeInsets.only(top: r == 0 ? 0 : gap),
                child: Row(
                  children: [
                    for (final (k, m) in row.indexed) ...[
                      if (k > 0) const SizedBox(width: gap),
                      Expanded(
                        child: Semantics(
                          button: true,
                          label: m.title ?? m.locationName,
                          child: GestureDetector(
                            key: ValueKey('trip-memory-${m.id}'),
                            onTap: scope.onOpenMemory == null ? null : () => scope.onOpenMemory!(m),
                            child: _Frame(
                              memory: m,
                              height: row.length == 1 ? box.maxWidth * .6 : (row.length == 2 ? box.maxWidth * .42 : box.maxWidth * .32),
                              radius: row.length == 1 ? 22 : 15,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      });
}

/// Снимок записи во всю ячейку: квадратная плитка обрезается по высоте.
class _Frame extends StatelessWidget {
  const _Frame({required this.memory, required this.height, required this.radius});

  final Memory memory;
  final double height, radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          height: height,
          child: LayoutBuilder(builder: (context, box) {
            final side = box.maxWidth > height ? box.maxWidth : height;
            return OverflowBox(
              maxWidth: side,
              maxHeight: side,
              child: PlaceThumb(memory: memory, size: side, radius: 0, iconSize: 34),
            );
          }),
        ),
      );
}

/// Новая марка ложится на стол и чуть вдавливается — с откликом.
class _Stamped extends StatefulWidget {
  const _Stamped({required this.fresh, required this.child});

  final bool fresh;
  final Widget child;

  @override
  State<_Stamped> createState() => _StampedState();
}

class _StampedState extends State<_Stamped> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520), value: widget.fresh ? 0 : 1);
  late final _size = Tween(begin: 1.22, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.value > 0 || _c.isAnimating) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
      return;
    }
    _c.forward();
    Future<void>.delayed(const Duration(milliseconds: 330), HapticFeedback.mediumImpact);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: CurvedAnimation(parent: _c, curve: const Interval(0, .5)),
        child: ScaleTransition(scale: _size, child: widget.child),
      );
}
