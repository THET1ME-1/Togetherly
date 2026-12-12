import 'dart:async';

import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/partner_clock.dart';
import '../../theme/app_theme.dart';
import '../../theme/fonts.dart';

/// Часы пары над кругом таймера на главной (12.12.2026, владелец: «может
/// где-то в этом месте сделать просто часы не крупно. Моё: 16:52,
/// Партнёра: 20:52»). Каждая пятая пара живёт в разных поясах (замер:
/// 6,4 тысячи из 33,5 тысячи активных). В одном поясе блока нет — время у
/// обоих одно.
///
/// Минута меняется ровно на границе минуты: свой таймер до следующей,
/// а не общий тик карточки, который мог отставать на минуту.
class PairClocks extends StatefulWidget {
  const PairClocks({super.key, required this.partnerZone, required this.theme, this.now});

  /// Пояс партнёра `±HH:MM` из его записи виджета (`zone`).
  final String? partnerZone;
  final AppTheme theme;

  /// Подмена часов в тестах.
  final DateTime Function()? now;

  /// Показывать ли блок: пояса разные.
  static bool shown(String? partnerZone, {DateTime? now}) => partnerClock(partnerZone, now: now) != null;

  @override
  State<PairClocks> createState() => _PairClocksState();
}

class _PairClocksState extends State<PairClocks> {
  Timer? _tick;

  DateTime get _now => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    final n = _now;
    final wait = Duration(seconds: 60 - n.second, milliseconds: -n.millisecond);
    _tick = Timer(wait.isNegative ? const Duration(seconds: 1) : wait, () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  static String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final theirs = partnerClock(widget.partnerZone, now: now);
    if (theirs == null) return const SizedBox.shrink();
    final t = widget.theme;
    final label = AppFonts.onest(size: 12.5, weight: 500, color: t.textSecondary);
    final time = AppFonts.onest(size: 14, weight: 700, color: t.textPrimary);
    final mine = trKey('homeClockMine'), partner = trKey('homeClockPartner');
    // Подписи столбиком слева, время столбиком справа — часы друг под другом.
    // Узко (крупный шрифт) — блок ужимается целиком, а не режется.
    return Semantics(
      container: true,
      label: '$mine ${_hm(now)}, $partner $theirs',
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          // Таблица по базовой линии: подпись мельче цифр, но стоит с ними
          // на одной строке.
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            defaultVerticalAlignment: TableCellVerticalAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              TableRow(children: [
                Padding(padding: const EdgeInsets.only(right: 8), child: Text(mine, style: label, maxLines: 1)),
                Text(_hm(now), key: const ValueKey('clock-mine'), style: time, maxLines: 1),
              ]),
              TableRow(children: [
                Padding(padding: const EdgeInsets.only(right: 8), child: Text(partner, style: label, maxLines: 1)),
                Text(theirs, key: const ValueKey('clock-partner'), style: time, maxLines: 1),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
