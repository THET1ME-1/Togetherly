import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/trips_text.dart';
import '../../models/trip.dart';
import '../../services/countries_service.dart';
import '../../services/trip_shelf.dart';
import '../../theme/fonts.dart';
import '../../widgets/map/country_panel.dart';
import '../../widgets/trips/trip_stamp.dart';
import 'trip_form_screen.dart';
import 'trip_screen.dart';
import 'trip_scope.dart';

/// Журнал страны: каждое посещение — марка, даты и сколько внутри.
class CountryJournalScreen extends StatelessWidget {
  const CountryJournalScreen({super.key, required this.scope, required this.code});

  final TripScope scope;
  final String code;

  Future<void> _new(BuildContext context) async {
    HapticFeedback.selectionClick();
    await addTrip(context, scope, code: code);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: scope.service,
        builder: (context, _) {
          final cs = scope.theme.colorScheme;
          final shelf = scope.shelf();
          final kit = scope.kit();
          final trips = shelf.book.inCountry(code).reversed.toList();
          final guesses = [
            for (final g in shelf.guesses)
              if (g.code == code && !scope.service.isHushed(g)) g,
          ].take(3);
          final marked = kit.kindOf(code).visited;
          return Theme(
            data: scope.theme,
            child: Scaffold(
              backgroundColor: cs.surface,
              body: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    TripTopBar(
                      title: kit.nameOf(code),
                      action: TripRoundButton(
                          key: const ValueKey('journal-add'), icon: Icons.add_rounded, tooltip: tr('new'), onTap: () => _new(context)),
                    ),
                    Expanded(
                      child: ListView(
                        key: const ValueKey('country-journal'),
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 28 + MediaQuery.paddingOf(context).bottom),
                        children: [
                          for (final g in guesses) ...[
                            TripGuessCard(
                                guess: g,
                                scope: scope,
                                shelf: shelf,
                                onAdded: (t) => TripScreen.open(context, scope, t.id, fresh: true)),
                            const SizedBox(height: 10),
                          ],
                          for (final t in trips) ...[
                            TripRow(trip: t, scope: scope, shelf: shelf, onTap: () => TripScreen.open(context, scope, t.id)),
                            const SizedBox(height: 10),
                          ],
                          if (trips.isEmpty) _empty(context, cs, kit, shelf),
                          if (trips.isEmpty && marked)
                            TextButton(
                              key: const ValueKey('journal-not-here'),
                              onPressed: () async {
                                final svc = CountriesService.instance;
                                final nav = Navigator.of(context);
                                await svc.answerApart(code);
                                if (svc.data.together.containsKey(code)) await svc.setTogether(code, false);
                                if (svc.data.iBeen(code)) await svc.setBeen(code, false);
                                if (nav.mounted) nav.pop();
                              },
                              style: TextButton.styleFrom(
                                  foregroundColor: cs.onSurfaceVariant,
                                  minimumSize: const Size.fromHeight(48),
                                  textStyle: AppFonts.onest(size: 14.5, weight: 650)),
                              child: Text(tr('notHere')),
                            ),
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

  Widget _empty(BuildContext context, ColorScheme cs, CountryKit kit, TripShelf shelf) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(30)),
        child: Column(
          children: [
            Opacity(
              opacity: .55,
              child: TripStamp(trip: Trip(id: '', code: code), kit: kit, number: 0, width: 112),
            ),
            const SizedBox(height: 16),
            Text(tr('empty'),
                textAlign: TextAlign.center, style: AppFonts.onest(size: 15, weight: 500, height: 1.35, color: cs.onSurface)),
            const SizedBox(height: 14),
            FilledButton(
              key: const ValueKey('journal-first'),
              onPressed: () => _new(context),
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                  textStyle: AppFonts.onest(size: 15.5, weight: 700)),
              child: Text(tr('new')),
            ),
          ],
        ),
      );
}

/// Форма новой поездки; записали — сразу её экран со свежей маркой.
Future<void> addTrip(BuildContext context, TripScope scope, {String? code, TripGuess? guess, List<String> take = const []}) async {
  final nav = Navigator.of(context);
  final got = await nav.push<Object>(
      MaterialPageRoute(builder: (_) => TripFormScreen(scope: scope, code: code, guess: guess, take: take)));
  if (got is Trip && nav.mounted) {
    await nav.push<void>(MaterialPageRoute(builder: (_) => TripScreen(scope: scope, tripId: got.id, fresh: true)));
  }
}

/// Строка журнала: марка, номер посещения, название, даты.
class TripRow extends StatelessWidget {
  const TripRow({super.key, required this.trip, required this.scope, required this.shelf, required this.onTap});

  final Trip trip;
  final TripScope scope;
  final TripShelf shelf;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final kit = scope.kit();
    final n = shelf.book.numberOf(trip), inside = shelf.inside(trip).length;
    final range = tripRange(trip, short: true);
    final wide = MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) >= 330;
    final facts = [
      if (trip.days > 0) trCount('days', trip.days),
      if (inside > 0) trCount('mem', inside),
    ].join(', ');
    return Material(
      key: ValueKey('trip-row-${trip.id}'),
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(30),
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 16, 14),
          child: Row(
            children: [
              Hero(tag: 'trip-${trip.id}', child: scope.stamp(trip, shelf, wide ? 122 : 98)),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (n > 0) Text(tripNth(n), style: AppFonts.onest(size: 13.5, weight: 700, color: cs.primary)),
                    const SizedBox(height: 5),
                    Text(trip.title.isNotEmpty ? trip.title : (range.isNotEmpty ? range : kit.nameOf(trip.code)),
                        style: AppFonts.unbounded(size: 16.5, weight: 700, height: 1.22, color: cs.onSurface)),
                    const SizedBox(height: 5),
                    Text([if (trip.title.isNotEmpty && range.isNotEmpty) range, if (facts.isNotEmpty) facts].join('\n'),
                        style: AppFonts.onest(size: 14.5, weight: 500, height: 1.35, color: cs.onSurfaceVariant)),
                    const SizedBox(height: 8),
                    TripWho(trip: trip, kit: kit),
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
