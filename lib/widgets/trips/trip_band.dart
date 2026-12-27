import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/trips_text.dart';
import '../../models/trip.dart';
import '../../screens/trips/trip_scope.dart';
import '../../services/trip_shelf.dart';
import '../../theme/fonts.dart';

/// Поездка в ленте воспоминаний: марка над своими записями.
class TripBand extends StatelessWidget {
  const TripBand({super.key, required this.trip, required this.scope, required this.shelf, required this.onTap});

  final Trip trip;
  final TripScope scope;
  final TripShelf shelf;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = scope.theme.colorScheme;
    final range = tripRange(trip, short: true);
    final facts = [
      if (trip.days > 0) trCount('days', trip.days),
      trCount('mem', shelf.inside(trip).length),
    ].join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Theme(
        data: scope.theme,
        child: Material(
          color: cs.primaryContainer,
          borderRadius: BorderRadius.circular(28),
          child: InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 12, 12),
              child: Row(
                children: [
                  Hero(tag: 'trip-${trip.id}', child: scope.stamp(trip, shelf, 72)),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tripTitle(trip, scope.kit()),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.unbounded(size: 16, weight: 700, height: 1.2, color: cs.onPrimaryContainer)),
                        const SizedBox(height: 4),
                        Text([if (range.isNotEmpty) range, facts].join('\n'),
                            style: AppFonts.onest(size: 14, weight: 500, height: 1.35, color: cs.onPrimaryContainer)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: cs.onPrimaryContainer),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
