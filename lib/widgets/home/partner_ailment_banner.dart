import 'package:flutter/material.dart';

import '../../models/ailment.dart';
import '../../services/locale_service.dart';
import '../../theme/theme_scope.dart';
import '../common/ailment_icon.dart';
import '../common/balanced_chips.dart';

/// Плашка на главной: партнёру нездоровится.
///
/// Вариант «Б. Заголовок и чипы» макета
/// https://claude.ai/artifact/MaZCdVhV9PtdTAjFV4tPry (выбор владельца
/// 16.12.2026). Белая подложка, как у плашек дней под ней; сверху «Аня
/// приболела» и время отметки, ниже каждое состояние своим чипом с рисунком и
/// цветом тяжести. Ряды — по правилу Kadr ([BalancedChips]): во всю ширину, по
/// длине подписей, сколько состояний — столько и чипов.
class PartnerAilmentBanner extends StatelessWidget {
  const PartnerAilmentBanner({
    super.key,
    required this.name,
    required this.gender,
    required this.entries,
    this.updatedAt,
    this.now,
  });

  final String name;

  /// `users.gender` партнёра как есть: род заголовку подбирает [plainGender].
  final String gender;
  final List<AilmentEntry> entries;
  final DateTime? updatedAt;

  /// Часы для подписи времени; тесты подставляют свои.
  final DateTime? now;

  /// Ширина чипа сверх подписи: поле слева, рисунок, зазор, поле справа.
  static const double _chipExtra = 4 + 26 + 4 + 12;
  static const TextStyle _chipText = TextStyle(fontSize: 13, fontWeight: FontWeight.w500);

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final t = context.appTheme;
    final title = ailmentBannerTitle(name, gender);
    final when = _whenText(updatedAt, now ?? DateTime.now());
    // Густота тона — как у невыбранного чипа в листе выбора: плашка повторяет
    // то, что человек отметил. На тёмной подложке гуще 20% жёлтый «лёгких»
    // состояний становился грязно-оливковым.
    const toneAlpha = 0.20;

    return Semantics(
      container: true,
      label: '$title: ${ailmentsLine(entries)}',
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: t.cardSurface,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                        color: t.textPrimary,
                      ),
                    ),
                  ),
                  if (when.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      when,
                      style: TextStyle(fontSize: 12, color: t.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            BalancedChips(
              count: entries.length,
              label: (i) => entries[i].shownLabel,
              extra: (_) => _chipExtra,
              style: _chipText,
              spacing: 6,
              runSpacing: 6,
              chip: (i, label) {
                final e = entries[i];
                return Container(
                  key: Key('partner-ailment-${e.id}'),
                  height: 32,
                  padding: const EdgeInsets.only(left: 4, right: 12),
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                      e.severity.color.withValues(alpha: toneAlpha),
                      t.cardSurface,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AilmentIcon(id: e.id, emoji: e.emoji, size: 26),
                      const SizedBox(width: 4),
                      Flexible(
                        child: DefaultTextStyle.merge(
                          style: TextStyle(color: t.textPrimary),
                          child: label,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// «Только что», «20 мин. назад», «3 ч. назад», «2 д. назад».
  static String _whenText(DateTime? at, DateTime now) {
    if (at == null) return '';
    final s = LocaleService.current;
    final d = now.difference(at);
    if (d.isNegative || d.inMinutes < 1) return s.justNow;
    if (d.inHours < 1) return s.minutesAgo(d.inMinutes);
    if (d.inDays < 1) return s.hoursAgo(d.inHours);
    return s.daysAgo(d.inDays);
  }
}
