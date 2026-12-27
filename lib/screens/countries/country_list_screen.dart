import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/pair_countries.dart';
import '../../theme/fonts.dart';
import '../../widgets/common/balanced_chips.dart';
import '../../widgets/map/country_panel.dart';

/// Все страны: сверху свои по цветам, ниже остальной мир, поиск. Отдаёт код
/// выбранной — карта летит к ней.
class CountryListScreen extends StatefulWidget {
  const CountryListScreen({super.key, required this.kit, required this.theme});

  final CountryKit kit;
  final ThemeData theme;

  @override
  State<CountryListScreen> createState() => _CountryListScreenState();
}

class _CountryListScreenState extends State<CountryListScreen> {
  final _query = TextEditingController();
  late final List<String> _all = widget.kit.names.sorted.where(widget.kit.listed).toList();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _pick(String code) => Navigator.pop(context, code);

  @override
  Widget build(BuildContext context) {
    final cs = widget.theme.colorScheme;
    final kit = widget.kit;
    final q = _query.text.trim();
    return Theme(
      data: widget.theme,
      child: Scaffold(
        backgroundColor: cs.surfaceContainer,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    Material(
                      color: cs.surfaceContainerHigh,
                      shape: const CircleBorder(),
                      child: IconButton(
                        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
                        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.arrow_back_rounded, color: cs.onSurface),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(trKey('wc.listTitle'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.unbounded(size: 18, weight: 700, color: cs.onSurface)),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                  key: const ValueKey('country-search'),
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  textInputAction: TextInputAction.search,
                  style: AppFonts.onest(size: 16, weight: 600, color: cs.onSurface),
                  decoration: InputDecoration(
                    hintText: trKey('wc.search'),
                    hintStyle: AppFonts.onest(size: 16, weight: 500, color: cs.onSurfaceVariant),
                    prefixIcon: Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
                    suffixIcon: q.isEmpty
                        ? null
                        : IconButton(
                            tooltip: trKey('wc.close'),
                            onPressed: () => setState(_query.clear),
                            icon: Icon(Icons.close_rounded, color: cs.onSurfaceVariant),
                          ),
                    filled: true,
                    fillColor: cs.surfaceContainerHigh,
                    contentPadding: const EdgeInsets.symmetric(vertical: 16),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                  ),
                ),
              ),
              Expanded(child: q.isEmpty ? _shelves(cs, kit) : _found(cs, kit, q)),
            ],
          ),
        ),
      ),
    );
  }

  EdgeInsets get _pad => EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom);

  Widget _found(ColorScheme cs, CountryKit kit, String q) {
    final hits = kit.names.search(q).where(kit.listed).toList();
    if (hits.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Text(trKey('wc.notFound'),
            textAlign: TextAlign.center, style: AppFonts.onest(size: 15.5, weight: 500, color: cs.onSurfaceVariant)),
      );
    }
    return ListView.builder(
      padding: _pad,
      itemCount: hits.length,
      itemBuilder: (_, i) =>
          CountryRow(key: ValueKey('country-row-${hits[i]}'), kit: kit, code: hits[i], flat: true, onTap: () => _pick(hits[i])),
    );
  }

  Widget _shelves(ColorScheme cs, CountryKit kit) {
    final kinds = kit.data.kinds;
    List<String> of(bool Function(CountryKind) test) => [
          for (final c in _all)
            if (kinds[c] case final k? when test(k)) c,
        ];
    final c = kit.colors;
    final shelves = [
      (trKey('wc.together'), BoxDecoration(color: c.together), of((k) => k == CountryKind.together)),
      (
        trKey('wc.apart'),
        BoxDecoration(gradient: LinearGradient(colors: [c.me, c.me, c.partner, c.partner], stops: const [0, .5, .5, 1])),
        of((k) => k == CountryKind.apart),
      ),
      (trKey('wc.onlyMe'), BoxDecoration(color: c.me), of((k) => k == CountryKind.me)),
      (
        trKey('wc.onlyPartner').replaceAll('{name}', kit.partnerName),
        BoxDecoration(color: c.partner),
        of((k) => k == CountryKind.partner),
      ),
      (trKey('wc.wants'), BoxDecoration(color: c.want), kit.data.wants.where(kit.listed).toList()),
    ];
    final rest = [for (final code in _all) if (!kinds.containsKey(code)) code];
    Widget title(String text, BoxDecoration? dot) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
          child: Row(
            children: [
              if (dot != null) ...[
                Container(width: 14, height: 14, decoration: dot.copyWith(borderRadius: BorderRadius.circular(5))),
                const SizedBox(width: 9),
              ],
              Expanded(child: Text(text, style: AppFonts.unbounded(size: 17, weight: 700, color: cs.onSurface))),
            ],
          ),
        );
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: _pad.copyWith(bottom: 0, top: 0),
          sliver: SliverList.list(
            children: [
              for (final (text, dot, codes) in shelves)
                if (codes.isNotEmpty) ...[
                  title(text, dot),
                  BalancedChips(
                    count: codes.length,
                    label: (i) => kit.nameOf(codes[i]),
                    style: AppFonts.onest(size: 13, weight: 650, height: 1.2),
                    extra: (i) => CountryTile.extraOf(context, kit, codes[i]),
                    chip: (i, _) => CountryTile(
                        key: ValueKey('country-tile-${codes[i]}'), kit: kit, code: codes[i], onTap: () => _pick(codes[i])),
                  ),
                ],
              if (rest.length < _all.length) title(trKey('wc.rest'), null),
            ],
          ),
        ),
        SliverPadding(
          padding: _pad,
          sliver: SliverList.builder(
            itemCount: rest.length,
            itemBuilder: (_, i) => CountryRow(
                key: ValueKey('country-row-${rest[i]}'), kit: kit, code: rest[i], flat: true, onTap: () => _pick(rest[i])),
          ),
        ),
      ],
    );
  }
}
