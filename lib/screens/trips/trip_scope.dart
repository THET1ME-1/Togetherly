import 'package:flutter/material.dart';

import '../../l10n/trips_text.dart';
import '../../models/memory.dart';
import '../../models/trip.dart';
import '../../services/countries_service.dart';
import '../../services/trip_shelf.dart';
import '../../theme/fonts.dart';
import '../../widgets/map/country_panel.dart';
import '../../widgets/map/place_marker.dart' show PlaceThumb;
import '../../widgets/trips/trip_stamp.dart';

/// Всё, что нужно экранам журнала. Собирают карта и лента; записи и отметки
/// берутся живыми, поэтому открытый экран видит правку партнёра сразу.
class TripScope {
  const TripScope({
    required this.kit,
    required this.memories,
    required this.theme,
    this.secretUnlocked = false,
    this.onOpenMemory,
  });

  final CountryKit Function() kit;
  final List<Memory> Function() memories;
  final ThemeData theme;
  final bool secretUnlocked;
  final ValueChanged<Memory>? onOpenMemory;

  CountriesService get service => CountriesService.instance;

  TripShelf shelf() =>
      TripShelf.of(memories(), service.trips, shapes: kit().shapes, secretUnlocked: secretUnlocked);

  Widget stamp(Trip t, TripShelf shelf, double width) =>
      TripStamp(trip: t, kit: kit(), number: shelf.book.numberOf(t), photo: shelf.coverOf(t), width: width);

  /// Поездка из подсказки — одним касанием, даты уже известны.
  Future<Trip> accept(TripGuess g, {required String who}) async {
    final t = Trip.dated(
        id: newTripId(), code: g.code, who: who, exact: TripExact.day, start: g.start, end: g.end, by: kit().myUid,
        at: DateTime.now().millisecondsSinceEpoch);
    await service.setTrip(t);
    return t;
  }
}

/// Название поездки: своё, иначе страна.
String tripTitle(Trip t, CountryKit kit) => t.title.isNotEmpty ? t.title : kit.nameOf(t.code);

/// Заголовок экрана журнала: круглая кнопка слева, название, кнопка справа.
class TripTopBar extends StatelessWidget {
  const TripTopBar({super.key, required this.title, this.close = false, this.action});

  final String title;
  final bool close;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = MaterialLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Row(
        children: [
          TripRoundButton(
            icon: close ? Icons.close_rounded : Icons.arrow_back_rounded,
            tooltip: close ? l.closeButtonTooltip : l.backButtonTooltip,
            onTap: () => Navigator.pop(context),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.unbounded(size: 18, weight: 700, color: cs.onSurface)),
          ),
          if (action != null) ...[const SizedBox(width: 10), action!],
        ],
      ),
    );
  }
}

class TripRoundButton extends StatelessWidget {
  const TripRoundButton({super.key, required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      style: IconButton.styleFrom(backgroundColor: cs.surfaceContainerHigh, foregroundColor: cs.onSurface),
      icon: Icon(icon),
    );
  }
}

/// Подсказка «Похоже, это была поездка»: снимки, даты и ответ одним касанием.
class TripGuessCard extends StatelessWidget {
  const TripGuessCard({super.key, required this.guess, required this.scope, required this.shelf, required this.onAdded, this.showCountry = false});

  final TripGuess guess;
  final TripScope scope;
  final TripShelf shelf;
  final ValueChanged<Trip> onAdded;

  /// В ленте страны не видно — название на первой строке.
  final bool showCountry;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final kit = scope.kit();
    final photos = [
      for (final id in guess.ids) ?shelf.memories[id],
    ];
    final again = shelf.book.inCountry(guess.code).isNotEmpty;
    // Все записи одного человека — второй ответ «Только …», иначе были оба.
    final single = guess.authors.length == 1 ? guess.authors.first : kit.myUid;
    Future<void> add(String who) async => onAdded(await scope.accept(guess, who: who));
    Widget button(String key, String text, Color bg, Color fg, VoidCallback onTap) => Expanded(
          child: FilledButton(
            key: ValueKey('$key-${guess.key}'),
            onPressed: onTap,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              shape: const StadiumBorder(),
              backgroundColor: bg,
              foregroundColor: fg,
            ),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, style: AppFonts.onest(size: 14.5, weight: 700, color: fg))),
          ),
        );
    return Container(
      key: ValueKey('trip-guess-${guess.key}'),
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 16),
      decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(showCountry ? '${kit.nameOf(guess.code)}, ${rangeText(TripExact.day, guess.start, guess.end, short: true)}' : tr(again ? 'guessAgain' : 'guess'),
                          style: AppFonts.onest(size: 16, weight: 700, height: 1.25, color: cs.onPrimaryContainer)),
                      const SizedBox(height: 2),
                      Text(
                        [showCountry ? tr(again ? 'guessAgain' : 'guess') : rangeText(TripExact.day, guess.start, guess.end), trCount('mem', guess.ids.length)].join(', '),
                        style: AppFonts.onest(size: 14.5, weight: 500, height: 1.3, color: cs.onPrimaryContainer),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                key: ValueKey('trip-later-${guess.key}'),
                tooltip: tr('later'),
                onPressed: () => scope.service.hush(guess),
                icon: Icon(Icons.close_rounded, color: cs.onPrimaryContainer),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 60,
            child: LayoutBuilder(builder: (context, box) {
              // Снимки внахлёст: сколько влезло, столько и видно.
              final n = photos.length.clamp(0, ((box.maxWidth - 70) / 46).floor() + 1);
              return Stack(
                children: [
                  for (var i = n - 1; i >= 0; i--)
                    Positioned(
                      left: i * 46,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(19)),
                        child: PlaceThumb(memory: photos[i], size: 54, radius: 16),
                      ),
                    ),
                ],
              );
            }),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Row(children: [
              button('trip-both', tr('together'), cs.primary, cs.onPrimary, () => add(kTripBoth)),
              const SizedBox(width: 6),
              button(
                  'trip-single',
                  single == kit.partnerUid ? tr('onlyPartner', {'name': kit.partnerName}) : tr('onlyMe'),
                  cs.surface,
                  cs.onSurface,
                  () => add(single)),
            ]),
          ),
        ],
      ),
    );
  }
}
