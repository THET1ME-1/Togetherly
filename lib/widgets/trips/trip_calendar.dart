import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/trips_text.dart';
import '../../models/trip.dart';
import '../../services/locale_service.dart';
import '../../theme/fonts.dart';
import '../common/fit_text.dart';

enum _Stage { days, months, years }

/// Выбор дат поездки: дни отрезком, месяц или год. До нужного года — два
/// касания: заголовок открывает года, год — месяцы.
class TripCalendar extends StatefulWidget {
  const TripCalendar({
    super.key,
    required this.exact,
    required this.start,
    required this.end,
    required this.today,
    required this.onChanged,
    this.marks = const {},
  });

  /// day, month или year.
  final TripExact exact;
  final DateTime? start, end;
  final DateTime today;

  /// Дни, где уже есть воспоминания из этой страны.
  final Set<DateTime> marks;
  final void Function(DateTime? start, DateTime? end) onChanged;

  @override
  State<TripCalendar> createState() => _TripCalendarState();
}

class _TripCalendarState extends State<TripCalendar> {
  late DateTime _month = _first(widget.start ?? widget.today);
  late _Stage _stage = _home;
  late int _lastYear = _pageOf(_month.year);

  static DateTime _first(DateTime d) => DateTime.utc(d.year, d.month);

  _Stage get _home => switch (widget.exact) {
        TripExact.month => _Stage.months,
        TripExact.year => _Stage.years,
        _ => _Stage.days,
      };

  int _pageOf(int year) => widget.today.year - 16 * ((widget.today.year - year) ~/ 16);

  @override
  void didUpdateWidget(TripCalendar old) {
    super.didUpdateWidget(old);
    if (old.exact != widget.exact) {
      _stage = _home;
      _lastYear = _pageOf(_month.year);
    }
  }

  void _step(int by) => setState(() {
        switch (_stage) {
          case _Stage.days:
            final next = DateTime.utc(_month.year, _month.month + by);
            if (!next.isAfter(widget.today)) _month = next;
          case _Stage.months:
            final y = _month.year + by;
            if (y <= widget.today.year) _month = DateTime.utc(y, _month.month);
          case _Stage.years:
            _lastYear = math.min(widget.today.year, _lastYear + 16 * by);
        }
      });

  bool get _canGoOn => switch (_stage) {
        _Stage.days => !DateTime.utc(_month.year, _month.month + 1).isAfter(widget.today),
        _Stage.months => _month.year < widget.today.year,
        _Stage.years => _lastYear < widget.today.year,
      };

  void _tapDay(DateTime d) {
    final a = widget.start;
    // Первое касание — приезд, второе — отъезд, третье начинает заново.
    if (a == null || widget.end != null || d.isBefore(a)) {
      widget.onChanged(d, null);
    } else {
      widget.onChanged(a, d);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final title = switch (_stage) {
      _Stage.days => monthTitle(_month.year, _month.month),
      _Stage.months => '${_month.year}',
      _Stage.years => '${_lastYear - 15}–$_lastYear',
    };
    Widget arrow(String key, IconData icon, VoidCallback? onTap) => IconButton(
          key: ValueKey(key),
          onPressed: onTap,
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          style: IconButton.styleFrom(backgroundColor: cs.surfaceContainerHighest, foregroundColor: cs.onSurface),
          icon: Icon(icon),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            arrow('trip-cal-prev', Icons.chevron_left_rounded, () => _step(-1)),
            const SizedBox(width: 8),
            Expanded(
              child: Center(
                child: _stage == _Stage.years
                    ? Text(title, style: AppFonts.unbounded(size: 16, weight: 700, color: cs.onSurface))
                    : TextButton.icon(
                        key: const ValueKey('trip-cal-title'),
                        onPressed: () => setState(() {
                          _lastYear = _pageOf(_month.year);
                          _stage = _Stage.years;
                        }),
                        style: TextButton.styleFrom(
                          foregroundColor: cs.onSurface,
                          backgroundColor: cs.surfaceContainerHighest,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
                          textStyle: AppFonts.unbounded(size: 15.5, weight: 700),
                        ),
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.arrow_drop_down_rounded),
                        label: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
              ),
            ),
            const SizedBox(width: 8),
            arrow('trip-cal-next', Icons.chevron_right_rounded, _canGoOn ? () => _step(1) : null),
          ],
        ),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 200),
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [for (final p in previous) Positioned(left: 0, right: 0, top: 0, child: p), ?current],
          ),
          child: KeyedSubtree(
            key: ValueKey((_stage, _stage == _Stage.years ? _lastYear : _stage == _Stage.months ? _month.year : _month)),
            child: switch (_stage) {
              _Stage.days => _days(cs),
              _Stage.months => _tiles(cs, [
                  for (var m = 1; m <= 12; m++)
                    (
                      'trip-month-$m',
                      monthTile(m),
                      widget.exact == TripExact.month && widget.start == DateTime.utc(_month.year, m),
                      DateTime.utc(_month.year, m).isAfter(widget.today)
                          ? null
                          : () {
                              setState(() {
                                _month = DateTime.utc(_month.year, m);
                                if (widget.exact == TripExact.day) _stage = _Stage.days;
                              });
                              if (widget.exact == TripExact.month) widget.onChanged(_month, null);
                            },
                    ),
                ]),
              _Stage.years => _tiles(cs, [
                  for (var y = _lastYear - 15; y <= _lastYear; y++)
                    (
                      'trip-year-$y',
                      '$y',
                      widget.exact == TripExact.year ? widget.start?.year == y : _month.year == y,
                      () {
                        setState(() {
                          _month = DateTime.utc(y, y == widget.today.year ? math.min(_month.month, widget.today.month) : _month.month);
                          if (widget.exact != TripExact.year) _stage = _Stage.months;
                        });
                        if (widget.exact == TripExact.year) widget.onChanged(DateTime.utc(y), null);
                      },
                    ),
                ]),
            },
          ),
        ),
      ],
    );
  }

  Widget _tiles(ColorScheme cs, List<(String, String, bool, VoidCallback?)> items) => Column(
        children: [
          for (var r = 0; r < items.length; r += 4)
            Padding(
              padding: EdgeInsets.only(top: r == 0 ? 0 : 6),
              child: Row(
                children: [
                  for (final (i, it) in items.sublist(r, r + 4).indexed) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: Material(
                        key: ValueKey(it.$1),
                        color: it.$3 ? cs.primary : cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: it.$4,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
                            child: FitText(it.$2,
                                textAlign: TextAlign.center,
                                style: AppFonts.onest(
                                    size: 14.5,
                                    weight: 650,
                                    color: it.$3 ? cs.onPrimary : cs.onSurface.withValues(alpha: it.$4 == null ? .35 : 1))),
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

  Widget _days(ColorScheme cs) {
    final lead = _month.weekday - 1;
    final last = DateTime.utc(_month.year, _month.month + 1, 0).day;
    final a = widget.start, b = widget.end ?? widget.start;
    final names = LocaleService.current.shortWeekdays;
    const cell = 44.0;
    return Column(
      children: [
        Row(children: [
          for (final n in names)
            Expanded(
              child: Center(
                child: FitText(n,
                    textAlign: TextAlign.center,
                    style: AppFonts.onest(size: 12.5, weight: 600, color: cs.onSurfaceVariant)),
              ),
            ),
        ]),
        const SizedBox(height: 4),
        for (var w = 0; w * 7 < lead + last; w++)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: SizedBox(
                      height: cell,
                      child: switch (w * 7 + i - lead + 1) {
                        final n when n < 1 || n > last => null,
                        final n => _day(cs, DateTime.utc(_month.year, _month.month, n), a, b, i),
                      },
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _day(ColorScheme cs, DateTime d, DateTime? a, DateTime? b, int column) {
    final inside = a != null && b != null && !d.isBefore(a) && !d.isAfter(b);
    final edge = inside && (d == a || d == b);
    final late_ = d.isAfter(widget.today);
    final fg = edge ? cs.onPrimary : cs.onSurface.withValues(alpha: late_ ? .32 : 1);
    return Semantics(
      button: true,
      selected: inside,
      child: InkResponse(
        key: ValueKey('trip-day-${d.day}'),
        onTap: late_ ? null : () => _tapDay(d),
        radius: 24,
        child: CustomPaint(
          painter: _DayBand(
            band: inside && a != b ? cs.primary.withValues(alpha: .24) : null,
            dot: edge ? cs.primary : null,
            from: d == a,
            to: d == b,
            left: column == 0 || d.day == 1,
            right: column == 6 || d.month != d.add(const Duration(days: 1)).month,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text('${d.day}', style: AppFonts.onest(size: 15.5, weight: 650, color: fg)),
              if (widget.marks.contains(d))
                Positioned(
                  bottom: 5,
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(color: edge ? cs.onPrimary : cs.primary, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Полоса отрезка и кружок на его краях.
class _DayBand extends CustomPainter {
  const _DayBand({required this.band, required this.dot, required this.from, required this.to, required this.left, required this.right});

  final Color? band, dot;
  final bool from, to, left, right;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.height, size.width) / 2, mid = size.center(Offset.zero);
    final color = band;
    if (color != null) {
      final a = from ? mid.dx : 0.0, b = to ? mid.dx : size.width;
      final round = Radius.circular(r);
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(a, mid.dy - r, b, mid.dy + r,
            topLeft: !from && left ? round : Radius.zero,
            bottomLeft: !from && left ? round : Radius.zero,
            topRight: !to && right ? round : Radius.zero,
            bottomRight: !to && right ? round : Radius.zero),
        Paint()..color = color,
      );
    }
    final d = dot;
    if (d != null) canvas.drawCircle(mid, r, Paint()..color = d);
  }

  @override
  bool shouldRepaint(_DayBand o) =>
      o.band != band || o.dot != dot || o.from != from || o.to != to || o.left != left || o.right != right;
}
