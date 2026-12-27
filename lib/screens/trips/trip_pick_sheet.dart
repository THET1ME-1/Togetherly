import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/trips_text.dart';
import '../../models/trip.dart';
import '../../services/countries_service.dart';
import '../../services/trip_shelf.dart';
import '../../theme/fonts.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/common/app_dialog.dart';
import 'country_journal_screen.dart' show addTrip;
import 'trip_scope.dart';

/// Поездки для этих записей: подходящая по датам первой, дальше по близости.
/// Второе — подошла ли первая.
({List<Trip> trips, bool fits}) tripsFor(TripShelf shelf, List<String> ids) {
  final memos = [for (final m in shelf.memos) if (ids.contains(m.id)) m];
  int far(Trip t) {
    final a = t.start, b = t.end;
    if (a == null || b == null || memos.isEmpty) return 1 << 30;
    var best = 1 << 30;
    for (final m in memos) {
      final d = m.day.isBefore(a) ? a.difference(m.day).inDays : (m.day.isAfter(b) ? m.day.difference(b).inDays : 0);
      if (d < best) best = d;
    }
    return best;
  }

  final list = shelf.book.newestFirst;
  final order = {for (final (i, t) in list.indexed) t.id: i};
  list.sort((a, b) {
    final n = far(a).compareTo(far(b));
    return n != 0 ? n : order[a.id]!.compareTo(order[b.id]!);
  });
  return (trips: list, fits: list.isNotEmpty && far(list.first) <= 1);
}

/// Даты и страна новой поездки — из самих записей.
TripGuess guessFrom(TripShelf shelf, List<String> ids) {
  final memos = [for (final m in shelf.memos) if (ids.contains(m.id)) m]..sort((a, b) => a.day.compareTo(b.day));
  final votes = <String, int>{};
  for (final m in memos) {
    final c = m.code;
    if (c != null) votes[c] = (votes[c] ?? 0) + 1;
  }
  return TripGuess(
    code: votes.isEmpty ? '' : votes.entries.reduce((a, b) => b.value > a.value ? b : a).key,
    start: memos.first.day,
    end: memos.last.day,
    ids: [for (final m in memos) m.id],
    authors: {for (final m in memos) m.author},
  );
}

/// «В какую поездку?». Отдаёт true, если записи переложили.
Future<bool> pickTripFor(BuildContext context, TripScope scope, List<String> ids) async {
  final shelf = scope.shelf();
  final (:trips, :fits) = tripsFor(shelf, ids);
  final inside = ids.any(shelf.where.containsKey);
  HapticFeedback.selectionClick();
  final got = await showAppSheet<Object>(
    context,
    background: scope.theme.colorScheme.surfaceContainer,
    builder: (sheet) => Theme(
      data: scope.theme,
      child: SheetScaffold(
        title: tr('whichTrip'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!fits) _Option.create(onTap: () => Navigator.pop(sheet, 'new')),
              for (final (i, t) in trips.take(30).indexed)
                _Option(
                  key: ValueKey('trip-option-${t.id}'),
                  best: fits && i == 0,
                  lead: scope.stamp(t, shelf, 58),
                  title: tripTitle(t, scope.kit()),
                  sub: [if (fits && i == 0) tr('fits'), if (t.start != null) tripRange(t, short: true)].join(', '),
                  onTap: () => Navigator.pop(sheet, t),
                ),
              if (fits) _Option.create(onTap: () => Navigator.pop(sheet, 'new')),
              if (inside)
                TextButton(
                  key: const ValueKey('trip-take-out'),
                  onPressed: () => Navigator.pop(sheet, 'out'),
                  style: TextButton.styleFrom(
                      foregroundColor: scope.theme.colorScheme.onSurfaceVariant,
                      minimumSize: const Size.fromHeight(48),
                      textStyle: AppFonts.onest(size: 14.5, weight: 650)),
                  child: Text(tr('takeOut')),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  if (got == null || !context.mounted) return false;
  final svc = CountriesService.instance;
  if (got is Trip) {
    HapticFeedback.mediumImpact();
    await svc.putMemories(ids, got.id);
    if (context.mounted) AppSnack.success(context, tr('moved', {'t': tripTitle(got, scope.kit())}));
    return true;
  }
  if (got == 'out') {
    await svc.putMemories(ids, '');
    if (context.mounted) AppSnack.info(context, tr('out'));
    return true;
  }
  final before = svc.trips.trips.length;
  await addTrip(context, scope, guess: guessFrom(shelf, ids), take: ids);
  return svc.trips.trips.length != before;
}

class _Option extends StatelessWidget {
  const _Option({super.key, required this.lead, required this.title, required this.sub, required this.onTap, this.best = false});

  _Option.create({required this.onTap})
      : lead = null,
        title = tr('new'),
        sub = tr('newHint'),
        best = false,
        super(key: const ValueKey('trip-option-new'));

  final Widget? lead;
  final String title, sub;
  final bool best;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = best ? cs.onPrimaryContainer : cs.onSurface;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: best ? cs.primaryContainer : cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 66,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: lead ??
                        Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(20)),
                          child: Icon(Icons.add_rounded, color: cs.onPrimary),
                        ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppFonts.onest(size: 15.5, weight: 700, height: 1.2, color: fg)),
                      if (sub.isNotEmpty)
                        Text(sub, style: AppFonts.onest(size: 14, weight: 500, height: 1.3, color: best ? fg : cs.onSurfaceVariant)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: best ? fg : cs.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
