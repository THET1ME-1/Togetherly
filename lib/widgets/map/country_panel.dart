import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/gender_text.dart';
import '../../models/pair_countries.dart';
import '../../services/map/country_names.dart';
import '../../services/map/country_shapes.dart';
import '../../theme/fonts.dart';
import '../common/fit_text.dart';
import 'country_colors.dart';
import 'country_piece.dart';

/// Всё, из чего рисуются страны вне глобуса: контуры, названия, отметки и
/// цвета темы. Одно на панель, список, картинку и «Мечта сбылась».
class CountryKit {
  const CountryKit({
    required this.shapes,
    required this.names,
    required this.data,
    required this.colors,
    required this.partnerName,
    required this.myGender,
    required this.partnerGender,
  });

  final CountryShapes shapes;
  final CountryNames names;
  final PairCountries data;
  final CountryColors colors;
  final String partnerName;
  final String myGender;
  final String partnerGender;

  String nameOf(String code) => names.of(code);
  CountryKind kindOf(String code) => data.kindOf(code);

  /// Страны, которые можно отметить: без Антарктиды.
  bool listed(String code) => code != 'ATA' && shapes.byCode.containsKey(code);

  /// Строка с родом: `wc.beenM`, `wc.beenF`, неизвестен — `wc.beenX`.
  static String gendered(String key, String gender) => trKey('$key${switch (plainGender(gender)) {
        'male' => 'M',
        'female' => 'F',
        _ => 'X',
      }}');

  String get beenLabel => gendered('wc.been', myGender);

  String status(String code) {
    final s = switch (kindOf(code)) {
      CountryKind.together => trKey('wc.stTogether'),
      CountryKind.apart => trKey('wc.stApart'),
      CountryKind.me => gendered('wc.stMe', myGender),
      CountryKind.partner => gendered('wc.stPartner', partnerGender),
      CountryKind.wantBoth => trKey('wc.stWantBoth'),
      CountryKind.want => trKey(data.mine[code]?.want ?? false ? 'wc.stWantMe' : 'wc.stWantPartner'),
      CountryKind.none => trKey('wc.stNone'),
    };
    return s.replaceAll('{name}', partnerName);
  }

  Widget piece(String code, Size size, {CountryKind? as}) {
    final shape = shapes.byCode[code];
    if (shape == null) return SizedBox.fromSize(size: size);
    return CountryPiece(shape: shape, kind: as ?? kindOf(code), colors: colors, size: size);
  }
}

/// Счёт стран: «Вместе», «Я», партнёр. Он же фильтр — нажал, и на глобусе
/// остались только эти.
class CountryCounts extends StatelessWidget {
  const CountryCounts({super.key, required this.kit, required this.filter, required this.onTap});

  final CountryKit kit;
  final CountryFilter? filter;
  final ValueChanged<CountryFilter> onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final calm = MediaQuery.disableAnimationsOf(context);
    final items = [
      (CountryFilter.together, trKey('wc.together'), kit.colors.together),
      (CountryFilter.me, trKey('wc.me'), kit.colors.me),
      (CountryFilter.partner, kit.partnerName, kit.colors.partner),
    ];
    return Row(
      children: [
        for (final (i, it) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              button: true,
              selected: filter == it.$1,
              child: GestureDetector(
                key: ValueKey('country-count-${it.$1.name}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onTap(it.$1),
                child: AnimatedContainer(
                  duration: Duration(milliseconds: calm ? 0 : 260),
                  curve: Curves.easeOutCubic,
                  constraints: const BoxConstraints(minHeight: 76),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  decoration: BoxDecoration(
                    color: filter == it.$1 ? cs.inverseSurface : cs.surfaceContainerHigh,
                    borderRadius: filter == it.$1 ? BorderRadius.circular(28) : _groupRadius(i, items.length),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${kit.data.count(it.$1)}',
                        maxLines: 1,
                        style: AppFonts.unbounded(
                            size: 25, weight: 700, height: 1, color: filter == it.$1 ? cs.onInverseSurface : cs.onSurface),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 11,
                            height: 11,
                            decoration: BoxDecoration(color: it.$3, borderRadius: BorderRadius.circular(4)),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: FitText(
                              it.$2,
                              style: AppFonts.onest(
                                  size: 13.5, weight: 650, color: filter == it.$1 ? cs.onInverseSurface : cs.onSurface),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Кнопки одной группы: снаружи круглее, чем между собой.
BorderRadius _groupRadius(int i, int count) => BorderRadius.horizontal(
      left: Radius.circular(i == 0 ? 28 : 20),
      right: Radius.circular(i == count - 1 ? 28 : 20),
    );

/// Ни одной страны ещё нет.
class CountryFirst extends StatelessWidget {
  const CountryFirst({super.key, required this.kit, required this.home, required this.onTap});

  final CountryKit kit;

  /// Страна, где человек сейчас; неизвестна — просто приглашение.
  final String? home;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final code = home;
    return Material(
      key: const ValueKey('country-first'),
      color: cs.primaryContainer,
      borderRadius: BorderRadius.circular(26),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              if (code == null)
                Icon(Icons.public_rounded, size: 40, color: cs.primary)
              else
                kit.piece(code, const Size(54, 54), as: CountryKind.together),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(trKey('wc.first'),
                        style: AppFonts.onest(size: 16.5, weight: 700, height: 1.2, color: cs.onPrimaryContainer)),
                    const SizedBox(height: 3),
                    Text(
                      code == null ? trKey('wc.firstAny') : trKey('wc.firstHome').replaceAll('{country}', kit.nameOf(code)),
                      style: AppFonts.onest(size: 14, weight: 500, height: 1.3, color: cs.onPrimaryContainer),
                    ),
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

/// «Турция есть в ваших воспоминаниях. Были там вместе?» — один раз.
class CountryAsk extends StatelessWidget {
  const CountryAsk({super.key, required this.kit, required this.code, required this.onYes, required this.onNo});

  final CountryKit kit;
  final String code;
  final VoidCallback onYes;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget button(String key, String text, Color bg, Color fg, VoidCallback onTap) => Expanded(
          child: FilledButton(
            key: ValueKey(key),
            onPressed: onTap,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              shape: const StadiumBorder(),
              backgroundColor: bg,
              foregroundColor: fg,
            ),
            child: FitText(text, textAlign: TextAlign.center, style: AppFonts.onest(size: 14.5, weight: 700, color: fg)),
          ),
        );
    return Container(
      key: const ValueKey('country-ask'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(26)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              kit.piece(code, const Size(54, 50), as: CountryKind.together),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(trKey('wc.ask').replaceAll('{country}', kit.nameOf(code)),
                        style: AppFonts.onest(size: 15.5, weight: 700, height: 1.25, color: cs.onPrimaryContainer)),
                    const SizedBox(height: 3),
                    Text(trKey('wc.askBody'),
                        style: AppFonts.onest(size: 14, weight: 500, color: cs.onPrimaryContainer)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(children: [
            button('country-ask-yes', trKey('wc.yes'), cs.primary, cs.onPrimary, onYes),
            const SizedBox(width: 6),
            button('country-ask-no', trKey('wc.no'), cs.surface, cs.onSurface, onNo),
          ]),
        ],
      ),
    );
  }
}

/// Плитка страны: силуэт и название.
class CountryTile extends StatelessWidget {
  const CountryTile({super.key, required this.kit, required this.code, required this.onTap});

  final CountryKit kit;
  final String code;
  final VoidCallback onTap;

  static const double pieceHeight = 58;

  /// Высота плитки под шрифт телефона.
  static double heightOf(BuildContext context) =>
      pieceHeight + 12 + 8 + 12 + MediaQuery.textScalerOf(context).scale(17);

  static final TextStyle _name = AppFonts.onest(size: 13, weight: 650, height: 1.2);

  /// Сколько плитка просит сверх своей подписи — для рядов [BalancedChips].
  static double extraOf(BuildContext context, CountryKit kit, String code) {
    final text = textWidth(kit.nameOf(code), _name, scaler: MediaQuery.textScalerOf(context));
    final piece = CountryPiece.widthFor(kit.shapes.byCode[code]!, pieceHeight, 104);
    return (piece > text ? piece - text : 0) + 28;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shape = kit.shapes.byCode[code]!;
    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 86),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                kit.piece(code, Size(CountryPiece.widthFor(shape, pieceHeight, 104), pieceHeight)),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Text(kit.nameOf(code),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.onest(size: 13, weight: 650, height: 1.2, color: cs.onSurface)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «Наши страны»: куда хотим и «Добавить».
class CountryStrip extends StatelessWidget {
  const CountryStrip({super.key, required this.kit, required this.onPick, required this.onAll, required this.onShare});

  final CountryKit kit;
  final ValueChanged<String> onPick;
  final VoidCallback onAll;

  /// null — показывать друзьям ещё нечего.
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wants = kit.data.wants.where(kit.listed).toList();
    final link = TextButton.styleFrom(
      foregroundColor: cs.primary,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      textStyle: AppFonts.onest(size: 14, weight: 700),
    );
    return Column(
      key: const ValueKey('country-strip'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: FitText(trKey('wc.title'), style: AppFonts.unbounded(size: 17, weight: 700, color: cs.onSurface)),
            ),
            if (onShare != null)
              TextButton(key: const ValueKey('country-share'), style: link, onPressed: onShare, child: Text(trKey('wc.picture'))),
            TextButton(key: const ValueKey('country-all'), style: link, onPressed: onAll, child: Text(trKey('wc.all'))),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: CountryTile.heightOf(context),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: wants.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) => i < wants.length
                ? CountryTile(key: ValueKey('country-want-${wants[i]}'), kit: kit, code: wants[i], onTap: () => onPick(wants[i]))
                : Material(
                    key: const ValueKey('country-add'),
                    color: cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(22),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: onAll,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 96),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          child: Column(
                            children: [
                              Expanded(child: Icon(Icons.add_rounded, size: 28, color: cs.primary)),
                              Text(trKey('wc.add'),
                                  style: AppFonts.onest(size: 13, weight: 650, height: 1.2, color: cs.primary)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Переносит только по словам: самое длинное не влезает — мельче шрифт, а не
/// «Итали-я» на узком экране.
class _WholeWords extends StatelessWidget {
  const _WholeWords(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        var longest = 1.0;
        for (final word in text.split(RegExp(r'[\s-]+'))) {
          final w = textWidth(word, style, scaler: scaler);
          if (w > longest) longest = w;
        }
        final k = ((box.maxWidth - 2) / longest).clamp(.55, 1.0);
        return Text(text, style: style.copyWith(fontSize: style.fontSize! * k));
      });
}

enum CountryMarkKind { me, together, want }

/// Карточка страны: силуэт, кто здесь был, отметки и год.
class CountryCard extends StatelessWidget {
  const CountryCard({
    super.key,
    required this.kit,
    required this.code,
    required this.thisYear,
    required this.onMark,
    required this.onYear,
    required this.onClose,
    this.photos,
  });

  final CountryKit kit;
  final String code;
  final int thisYear;
  final ValueChanged<CountryMarkKind> onMark;
  final ValueChanged<int?> onYear;
  final VoidCallback onClose;

  /// Фото, снятые в этой стране.
  final Widget? photos;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final d = kit.data;
    final together = d.kindOf(code) == CountryKind.together;
    final me = !together && d.iBeen(code);
    final want = !together && !me && (d.mine[code]?.want ?? false);
    final dark = cs.brightness == Brightness.dark;
    final onMe = dark ? cs.surface : cs.onSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            kit.piece(code, const Size(96, 92)),
            const SizedBox(width: 16),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _WholeWords(kit.nameOf(code),
                        key: const ValueKey('country-name'),
                        style: AppFonts.unbounded(size: 21, weight: 700, height: 1.15, color: cs.onSurface)),
                    const SizedBox(height: 6),
                    Text(kit.status(code),
                        style: AppFonts.onest(size: 15, weight: 500, height: 1.3, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('country-close'),
              tooltip: trKey('wc.close'),
              onPressed: onClose,
              icon: Icon(Icons.close_rounded, color: cs.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            _mark(context, 0, 'me', Icons.person_rounded, kit.beenLabel, me, kit.colors.me, onMe,
                () => onMark(CountryMarkKind.me)),
            const SizedBox(width: 6),
            _mark(context, 1, 'together', Icons.favorite_rounded, trKey('wc.together'), together, cs.primary, cs.onPrimary,
                () => onMark(CountryMarkKind.together)),
            const SizedBox(width: 6),
            _mark(context, 2, 'want', Icons.flight_rounded, trKey('wc.want'), want, cs.primaryContainer,
                cs.onPrimaryContainer, () => onMark(CountryMarkKind.want)),
          ],
        ),
        if (together || me) ...[
          const SizedBox(height: 12),
          _Years(key: ValueKey('country-years-$code'), year: d.yearOf(code), thisYear: thisYear, onYear: onYear),
        ],
        if (photos != null) ...[const SizedBox(height: 14), photos!],
      ],
    );
  }

  Widget _mark(BuildContext context, int i, String key, IconData icon, String label, bool on, Color bg, Color fg,
      VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    final ink = on ? fg : cs.onSurface;
    final calm = MediaQuery.disableAnimationsOf(context);
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          key: ValueKey('country-mark-$key'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: Duration(milliseconds: calm ? 0 : 260),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 82),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            decoration: BoxDecoration(
              color: on ? bg : cs.surfaceContainerHigh,
              borderRadius: on ? BorderRadius.circular(28) : _groupRadius(i, 3),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 24, color: ink),
                const SizedBox(height: 7),
                FitText(label, textAlign: TextAlign.center, style: AppFonts.onest(size: 14.5, weight: 700, color: ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Лента годов: «Не помню», этот год и дальше назад.
class _Years extends StatefulWidget {
  const _Years({super.key, required this.year, required this.thisYear, required this.onYear});

  final int? year;
  final int thisYear;
  final ValueChanged<int?> onYear;

  @override
  State<_Years> createState() => _YearsState();
}

class _YearsState extends State<_Years> {
  final _picked = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Выбранный год — в середину ленты, если он уехал за край.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _picked.currentContext;
      if (c != null) Scrollable.ensureVisible(c, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final years = <int?>[null, for (var y = widget.thisYear; y > widget.thisYear - 50; y--) y];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final (i, y) in years.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            KeyedSubtree(
              key: y == widget.year ? _picked : null,
              child: Semantics(
                selected: y == widget.year,
                child: Material(
                  key: ValueKey('country-year-${y ?? 'none'}'),
                  color: y == widget.year ? cs.inverseSurface : cs.surfaceContainerHigh,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => widget.onYear(y),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Text(y == null ? trKey('wc.noYear') : '$y',
                          style: AppFonts.onest(
                              size: 14.5, weight: 650, color: y == widget.year ? cs.onInverseSurface : cs.onSurface)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Строка страны в карточке места: место и страна ведут друг в друга.
class CountryRow extends StatelessWidget {
  const CountryRow({super.key, required this.kit, required this.code, required this.onTap, this.flat = false});

  final CountryKit kit;
  final String code;
  final VoidCallback onTap;

  /// В списке стран строка без своей плашки.
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final kind = kit.kindOf(code);
    return Material(
      color: flat ? Colors.transparent : cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(flat ? 18 : 24),
      child: InkWell(
        borderRadius: BorderRadius.circular(flat ? 18 : 24),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: flat ? 8 : 12),
          child: Row(
            children: [
              kit.piece(code, flat ? const Size(42, 38) : const Size(50, 44)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(kit.nameOf(code), style: AppFonts.onest(size: 16, weight: 650, height: 1.2, color: cs.onSurface)),
                    if (!flat || kind != CountryKind.none)
                      Text(kit.status(code),
                          style: AppFonts.onest(size: 14, weight: 500, height: 1.3, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              if (!flat) Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
