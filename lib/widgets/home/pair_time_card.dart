import 'dart:async';

import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/pair_time.dart';
import '../../theme/app_theme.dart';
import '../../theme/fonts.dart';
import '../avatar_widget.dart';

/// Карточка «Наше время» (макет https://claude.ai/artifact/UnLTU8hUD4Fe6zmkiwSXZR):
/// выезжает из-под аватарок на главной, если их потянуть вниз. Две строки —
/// я и партнёр: аватарка, имя, время суток, часы с солнцем или месяцем; ниже
/// плашка «Аня: на 4 ч позже». Минута меняется ровно на её границе.
class PairTimeCard extends StatefulWidget {
  const PairTimeCard({
    super.key,
    required this.theme,
    required this.myUid,
    required this.myAvatarUrl,
    required this.partnerUid,
    required this.partnerAvatarUrl,
    required this.partnerName,
    required this.partnerZone,
    this.now,
  });

  final AppTheme theme;
  final String myUid;
  final String myAvatarUrl;
  final String partnerUid;
  final String partnerAvatarUrl;
  final String partnerName;
  final String? partnerZone;

  /// Подмена часов в тестах.
  final DateTime Function()? now;

  @override
  State<PairTimeCard> createState() => _PairTimeCardState();
}

class _PairTimeCardState extends State<PairTimeCard> {
  Timer? _tick;

  DateTime get _now => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    final n = _now;
    final wait = Duration(milliseconds: 60000 - n.second * 1000 - n.millisecond);
    _tick = Timer(wait.inMilliseconds <= 0 ? const Duration(seconds: 1) : wait, () {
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

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final time = pairTimeOf(widget.partnerZone, now: _now);
    if (time == null) return const SizedBox.shrink();
    final night = t.brightness == Brightness.dark;
    final sun = night ? const Color(0xFFFFC861) : const Color(0xFFE8A21A);
    final moon = night ? const Color(0xFFB9C3FF) : const Color(0xFF5B5FA8);
    // Плашка разницы: в тёмной теме акцент светлее, иначе красное на тёмном тонет.
    final accent = night ? Color.lerp(t.primary, Colors.white, .28)! : t.primary;

    Widget row(String uid, String url, String name, DateTime at, Key key) {
      final part = dayPartOf(at.hour);
      final day = part == DayPart.morning || part == DayPart.day;
      return Row(key: key, children: [
        AvatarWidget(uid: uid, liveUrl: url, name: name, size: 36, primary: t.primary, showFrame: false),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: AppFonts.onest(size: 14.5, weight: 600, color: t.textPrimary)),
            Text(trKey(dayPartKey(part)), maxLines: 1,
                style: AppFonts.onest(size: 12.5, weight: 500, color: t.textSecondary)),
          ]),
        ),
        const SizedBox(width: 8),
        Text(hm(at), style: AppFonts.unbounded(size: 22, weight: 700, color: t.textPrimary)),
        const SizedBox(width: 6),
        Icon(day ? Icons.light_mode_rounded : Icons.bedtime_rounded, size: 20, color: day ? sun : moon),
      ]);
    }

    return Semantics(
      container: true,
      label: trKey('ptTitle'),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: t.cardSurface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: t.divider, width: 1.5),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          row(widget.myUid, widget.myAvatarUrl, trKey('ptYou'), time.mine, const ValueKey('pair-time-mine')),
          const SizedBox(height: 10),
          row(widget.partnerUid, widget.partnerAvatarUrl, widget.partnerName, time.theirs,
              const ValueKey('pair-time-partner')),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: night ? .16 : .12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                pairTimeDiffText(time.diff, widget.partnerName),
                key: const ValueKey('pair-time-diff'),
                style: AppFonts.onest(size: 12.5, weight: 600, color: accent),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
