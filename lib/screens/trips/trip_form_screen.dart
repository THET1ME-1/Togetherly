import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/trips_text.dart';
import '../../models/memory.dart';
import '../../models/pair_countries.dart' show CountryKind;
import '../../models/trip.dart';
import '../../services/countries_service.dart';
import '../../theme/fonts.dart';
import '../../widgets/common/app_dialog.dart';
import '../../widgets/common/fit_text.dart';
import '../../widgets/map/country_panel.dart';
import '../../widgets/map/place_marker.dart' show PlaceThumb;
import '../../widgets/trips/trip_calendar.dart';
import '../countries/country_list_screen.dart';
import 'trip_scope.dart';

/// Удалили поездку из формы — экран поездки под ней закрывается тоже.
const Object kTripDeleted = Object();

/// Новая поездка или правка. Обязательна только страна: дат можно не помнить.
/// Отдаёт [Trip] или [kTripDeleted].
class TripFormScreen extends StatefulWidget {
  const TripFormScreen({super.key, required this.scope, this.code, this.existing, this.guess, this.take = const []});

  final TripScope scope;
  final String? code;
  final Trip? existing;

  /// Даты и записи уже известны.
  final TripGuess? guess;

  /// Записи, которые попадут в поездку, даже если даты потом поменяют.
  final List<String> take;

  @override
  State<TripFormScreen> createState() => _TripFormScreenState();
}

class _TripFormScreenState extends State<TripFormScreen> {
  late final Trip? _was = widget.existing;
  late final String _id = _was?.id ?? newTripId();
  late String? _code = _was?.code ?? ((widget.guess?.code ?? '').isNotEmpty ? widget.guess!.code : widget.code);
  late TripExact _exact = _was?.exact ?? TripExact.day;
  late DateTime? _start = _was?.start ?? widget.guess?.start;
  late DateTime? _end = _was == null ? widget.guess?.end : (_was.exact == TripExact.day ? _was.end : null);
  late String _who = _was?.who ?? kTripBoth;
  late final _title = TextEditingController(text: _was?.title);
  late final _note = TextEditingController(text: _was?.note);

  /// Снятые с поездки: лежат в датах, но не оттуда.
  final Set<String> _out = {};

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  CountryKit get _kit => widget.scope.kit();
  bool get _ready => _code != null && (_exact == TripExact.none || _start != null);

  Trip? get _draft {
    final code = _code;
    if (code == null) return null;
    return Trip.dated(
      id: _id,
      code: code,
      who: _who,
      exact: _start == null ? TripExact.none : _exact,
      start: _start,
      end: _end,
      title: _title.text.trim(),
      note: _note.text.trim(),
      cover: _was?.cover ?? '',
      by: _was?.by ?? _kit.myUid,
      at: _was?.at ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Что окажется внутри с этими датами.
  List<Memory> _inside() {
    final d = _draft;
    if (d == null) return const [];
    final shelf = widget.scope.shelf();
    var book = shelf.book.withTrip(d);
    if (widget.take.isNotEmpty) book = book.withPut(widget.take, d.id);
    final where = book.spread(shelf.memos);
    return [
      for (final e in where.entries)
        if (e.value == d.id) shelf.memories[e.key]!,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  Set<DateTime> _marks() {
    final code = _code;
    if (code == null) return const {};
    final shelf = widget.scope.shelf();
    return {
      for (final m in shelf.memos)
        if (m.code == code && (!shelf.where.containsKey(m.id) || shelf.where[m.id] == _id)) m.day,
    };
  }

  Future<void> _pickCountry() async {
    final code = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => CountryListScreen(kit: _kit, theme: widget.scope.theme)));
    if (code != null && mounted) setState(() => _code = code);
  }

  Future<void> _save() async {
    final d = _draft;
    if (d == null || !_ready) return;
    HapticFeedback.mediumImpact();
    final svc = CountriesService.instance;
    final inside = {for (final m in _inside()) m.id};
    final nav = Navigator.of(context);
    await svc.setTrip(d);
    final keep = [for (final id in widget.take) if (!_out.contains(id)) id];
    await svc.putMemories(keep, d.id);
    await svc.putMemories([for (final id in _out) if (inside.contains(id)) id], '');
    if (mounted) nav.pop(d);
  }

  Future<void> _delete() async {
    final nav = Navigator.of(context);
    final ok = await AppDialog.confirm(context,
        title: tr('delete'),
        message: tr('deleteBody'),
        confirmLabel: tr('delete'),
        cancelLabel: tr('cancel'),
        destructive: true,
        icon: Icons.delete_rounded);
    if (!ok) return;
    await CountriesService.instance.removeTrip(_id);
    if (mounted) nav.pop(kTripDeleted);
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.scope.theme.colorScheme;
    final kit = _kit;
    final inside = _inside();
    return Theme(
      data: widget.scope.theme,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              TripTopBar(title: tr(_was == null ? 'new' : 'edit'), close: true),
              Expanded(
                child: ListView(
                  key: const ValueKey('trip-form'),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    _countryRow(cs, kit),
                    const SizedBox(height: 10),
                    _card(cs, [
                      _Segments<TripExact>(
                        values: [
                          (TripExact.day, tr('dates'), 'day'),
                          (TripExact.month, tr('month'), 'month'),
                          (TripExact.year, tr('year'), 'year'),
                          (TripExact.none, tr('forgot'), 'none'),
                        ],
                        value: _exact,
                        onChanged: _setExact,
                      ),
                      const SizedBox(height: 14),
                      if (_exact != TripExact.none)
                        TripCalendar(
                          exact: _exact,
                          start: _start,
                          end: _end,
                          today: dayOnly(DateTime.now()),
                          marks: _marks(),
                          onChanged: (a, b) {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _start = a;
                              _end = b;
                            });
                          },
                        ),
                      if (_exact != TripExact.none) const SizedBox(height: 12),
                      _sum(cs),
                    ]),
                    const SizedBox(height: 10),
                    _card(cs, [
                      _label(cs, tr('who')),
                      _Segments<String>(
                        values: [
                          (kTripBoth, tr('bothOfUs'), 'both'),
                          (kit.myUid, tr('onlyMe'), 'me'),
                          (kit.partnerUid, tr('onlyPartner', {'name': kit.partnerName}), 'partner'),
                        ],
                        value: _who,
                        onChanged: (v) => setState(() => _who = v),
                      ),
                    ]),
                    if (inside.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _card(cs, [
                        _label(cs, '${tr('inside')}: ${inside.where((m) => !_out.contains(m.id)).length}'),
                        SizedBox(
                          height: 78,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            clipBehavior: Clip.none,
                            itemCount: inside.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 8),
                            itemBuilder: (_, i) => TripPickTile(
                              memory: inside[i],
                              size: 78,
                              on: !_out.contains(inside[i].id),
                              onTap: () => setState(() {
                                if (!_out.remove(inside[i].id)) _out.add(inside[i].id);
                              }),
                            ),
                          ),
                        ),
                      ]),
                    ],
                    const SizedBox(height: 10),
                    _card(cs, [
                      _field(cs, 'trip-title', _title, tr('nameHint'), tr('name'), 1, 80),
                      const SizedBox(height: 8),
                      _field(cs, 'trip-note', _note, tr('note'), tr('note'), 5, 2000),
                    ]),
                    if (_was != null) ...[
                      const SizedBox(height: 14),
                      TextButton.icon(
                        key: const ValueKey('trip-delete'),
                        onPressed: _delete,
                        style: TextButton.styleFrom(
                            foregroundColor: cs.error,
                            minimumSize: const Size.fromHeight(48),
                            textStyle: AppFonts.onest(size: 15, weight: 700)),
                        icon: const Icon(Icons.delete_rounded, size: 20),
                        label: Text(tr('delete')),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 14 + MediaQuery.paddingOf(context).bottom),
                child: FilledButton(
                  key: const ValueKey('trip-save'),
                  onPressed: _ready ? _save : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    shape: const StadiumBorder(),
                    textStyle: AppFonts.onest(size: 16, weight: 700),
                  ),
                  child: Text(tr('save')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _setExact(TripExact v) => setState(() {
        // Точные даты не теряются, если заглянуть в «Месяц» и вернуться.
        if (v == TripExact.month && _start != null) _start = DateTime.utc(_start!.year, _start!.month);
        if (v == TripExact.year && _start != null) _start = DateTime.utc(_start!.year);
        if (v == TripExact.day && _exact != TripExact.day && _exact != TripExact.none) _start = null;
        if (v != TripExact.day) _end = null;
        _exact = v;
      });

  Widget _countryRow(ColorScheme cs, CountryKit kit) {
    final code = _code;
    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        key: const ValueKey('trip-country'),
        borderRadius: BorderRadius.circular(28),
        onTap: _pickCountry,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              if (code == null) Icon(Icons.public_rounded, size: 34, color: cs.primary) else kit.piece(code, const Size(52, 46), as: _kindOfDraft(kit)),
              const SizedBox(width: 16),
              Expanded(
                child: Text(code == null ? tr('where') : kit.nameOf(code),
                    style: AppFonts.unbounded(size: 17, weight: 700, height: 1.2, color: cs.onSurface)),
              ),
              Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sum(ColorScheme cs) {
    final d = _draft;
    final a = _start;
    final (main, sub) = switch (_exact) {
      TripExact.none => ('', tr('noDates')),
      _ when a == null => (tr(_exact == TripExact.month ? 'whichMonth' : 'whenIn'), ''),
      _ => (
          rangeText(_exact, a, _end ?? a, short: true),
          _exact != TripExact.day ? '' : (_end == null ? tr('whenOut') : trCount('days', d?.days ?? _end!.difference(a).inDays + 1)),
        ),
    };
    return Wrap(
      spacing: 12,
      runSpacing: 2,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (main.isNotEmpty)
          Text(main, key: const ValueKey('trip-sum'), style: AppFonts.unbounded(size: 16.5, weight: 700, height: 1.25, color: cs.onSurface)),
        if (sub.isNotEmpty) Text(sub, style: AppFonts.onest(size: 14.5, weight: 500, color: cs.onSurfaceVariant)),
      ],
    );
  }

  Widget _card(ColorScheme cs, List<Widget> children) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _label(ColorScheme cs, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: AppFonts.onest(size: 15.5, weight: 700, color: cs.onSurface)),
      );

  Widget _field(ColorScheme cs, String key, TextEditingController c, String hint, String label, int lines, int max) => TextField(
        key: ValueKey(key),
        controller: c,
        minLines: 1,
        maxLines: lines,
        maxLength: max,
        textCapitalization: TextCapitalization.sentences,
        onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
        style: AppFonts.onest(size: 16, weight: 600, color: cs.onSurface),
        decoration: InputDecoration(
          hintText: hint,
          hintMaxLines: 2,
          hintStyle: AppFonts.onest(size: 16, weight: 500, color: cs.onSurfaceVariant),
          counterText: '',
          filled: true,
          fillColor: cs.surfaceContainerHighest,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
        ),
      );

  /// Силуэт в форме — цветом того, кто был.
  CountryKind _kindOfDraft(CountryKit kit) => _who == kTripBoth
      ? CountryKind.together
      : _who == kit.partnerUid
          ? CountryKind.partner
          : CountryKind.me;
}

/// Снимок с галочкой: внутри поездки или нет.
class TripPickTile extends StatelessWidget {
  const TripPickTile({super.key, required this.memory, required this.size, required this.on, required this.onTap});

  final Memory memory;
  final double size;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      label: memory.title ?? memory.locationName,
      child: GestureDetector(
        key: ValueKey('trip-pick-${memory.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Stack(
          children: [
            AnimatedOpacity(
              opacity: on ? 1 : .42,
              duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 180),
              child: PlaceThumb(memory: memory, size: size, radius: size * .25, iconSize: size * .36),
            ),
            Positioned(
              right: 6,
              top: 6,
              child: Container(
                width: 25,
                height: 25,
                decoration: BoxDecoration(color: on ? cs.primary : cs.surface, shape: BoxShape.circle),
                child: on ? Icon(Icons.check_rounded, size: 17, color: cs.onPrimary) : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Выбор одного из ряда поровну. Не влезают словами — встают в два ряда.
class _Segments<T> extends StatelessWidget {
  const _Segments({required this.values, required this.value, required this.onChanged});

  final List<(T, String, String)> values;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = AppFonts.onest(size: 14.5, weight: 650);
    final calm = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      final cell = (box.maxWidth - 4 * (values.length - 1)) / values.length - 16;
      final tight = values.any((v) => textWidth(v.$2, style, scaler: scaler) * .82 > cell);
      final perRow = tight ? 2 : values.length;
      final rows = [for (var i = 0; i < values.length; i += perRow) values.sublist(i, (i + perRow).clamp(0, values.length))];
      return Column(
        children: [
          for (final (r, row) in rows.indexed)
            Padding(
              padding: EdgeInsets.only(top: r == 0 ? 0 : 4),
              child: Row(
                children: [
                  for (final (i, v) in row.indexed) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: v.$1 == value,
                        child: GestureDetector(
                          key: ValueKey('trip-seg-${v.$3}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            onChanged(v.$1);
                          },
                          child: AnimatedContainer(
                            duration: Duration(milliseconds: calm ? 0 : 240),
                            curve: Curves.easeOutCubic,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
                            decoration: BoxDecoration(
                              color: v.$1 == value ? cs.inverseSurface : cs.surfaceContainerHighest,
                              borderRadius: v.$1 == value
                                  ? BorderRadius.circular(23)
                                  : BorderRadius.horizontal(
                                      left: Radius.circular(i == 0 ? 23 : 14), right: Radius.circular(i == row.length - 1 ? 23 : 14)),
                            ),
                            child: FitText(v.$2,
                                textAlign: TextAlign.center,
                                style: style.copyWith(color: v.$1 == value ? cs.onInverseSurface : cs.onSurface)),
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
}
