import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/counter_pause.dart';
import '../../screens/date_time_picker_screen.dart';
import '../../services/locale_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/profile_theme.dart';
import '../../utils/couple_days.dart';
import '../../utils/widget_dates.dart';

/// «На паузе с 26 декабря»; год — когда он не нынешний.
String pausedSinceText(CounterPause pause) =>
    trKey('cp.since').replaceAll('{date}', _date(pause.from));

String _date(DateTime d) =>
    d.year == DateTime.now().year ? widgetDateShort(d) : widgetDateLong(d);

/// Пауза в окне правки таймера отношений: поставить, продолжить, удалить.
///
/// Меняет черновик окна ([onChanged]), как и дата над ним: число сверху сразу
/// показывает итог, а сохраняет всё одна кнопка внизу.
class CounterPauseSection extends StatelessWidget {
  const CounterPauseSection({
    super.key,
    required this.cs,
    required this.theme,
    required this.start,
    required this.pauses,
    required this.onChanged,
  });

  final ColorScheme cs;
  final AppTheme theme;
  final DateTime start;
  final CounterPauses pauses;
  final ValueChanged<CounterPauses> onChanged;

  Future<void> _pause(BuildContext context) async {
    final now = DateTime.now();
    final picked = await Navigator.of(context).push<DateTime>(
      MaterialPageRoute<DateTime>(
        builder: (_) => DateTimePickerScreen(
          title: trKey('cp.pickDay'),
          theme: theme,
          initial: now,
          latest: now,
          firstYear: start.year,
          lastYear: now.year,
          withTime: false,
        ),
        settings: const RouteSettings(name: '/date_picker'),
      ),
    );
    if (picked == null || !context.mounted) return;
    final first = pauses.earliest(start);
    onChanged(pauses.pauseFrom(picked.isBefore(first) ? first : picked));
  }

  @override
  Widget build(BuildContext context) {
    final open = pauses.open;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in pauses.list)
          if (p.to != null) ...[
            const SizedBox(height: 8),
            _past(p),
          ],
        const SizedBox(height: 8),
        open == null ? _start(context) : _paused(open),
      ],
    );
  }

  Widget _box({required Color color, required Widget child}) => Material(
        color: color,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: child,
      );

  Widget _start(BuildContext context) => _box(
        color: cs.surfaceContainerHigh,
        child: InkWell(
          key: const Key('counter-pause'),
          onTap: () => _pause(context),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(child: _title(trKey('cp.pause'), cs.onSurface)),
                const SizedBox(width: 12),
                Icon(Icons.pause_circle_outline_rounded, color: cs.primary, size: 22),
              ],
            ),
          ),
        ),
      );

  Widget _paused(CounterPause open) => _box(
        color: cs.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.pause_circle_rounded, color: cs.onSecondaryContainer, size: 22),
                  const SizedBox(width: 10),
                  Expanded(child: _title(pausedSinceText(open), cs.onSecondaryContainer)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      key: const Key('counter-pause-remove'),
                      style: _button(cs.onSecondaryContainer.withValues(alpha: 0.10), cs.onSecondaryContainer),
                      onPressed: () => onChanged(pauses.without(open)),
                      child: _label(trKey('cp.remove')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextButton(
                      key: const Key('counter-resume'),
                      style: _button(cs.primary, cs.onPrimary),
                      onPressed: () => onChanged(pauses.resumeOn(DateTime.now())),
                      child: _label(trKey('cp.resume')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );

  /// Прошлая пауза: удалил — её дни снова в счёте.
  Widget _past(CounterPause p) => _box(
        color: cs.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${trKey('cp.past')} · '
                      '${LocaleService.current.timerDaysCount(calendarDaysBetween(p.from, p.to!))}',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: cs.primary),
                    ),
                    const SizedBox(height: 2),
                    _title('${_date(p.from)} – ${_date(p.to!)}', cs.onSurface),
                  ],
                ),
              ),
              IconButton(
                tooltip: trKey('cp.remove'),
                onPressed: () => onChanged(pauses.without(p)),
                icon: Icon(Icons.delete_outline_rounded, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );

  Widget _title(String text, Color color) => Text(
        text,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color),
      );

  /// Обе кнопки одного роста: у темы залитая выше текстовой.
  ButtonStyle _button(Color background, Color foreground) => TextButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        textStyle: const TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 14.5, fontWeight: FontWeight.w600),
      );

  Widget _label(String text) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, maxLines: 1, softWrap: false),
      );
}

/// Подпись под кругом, пока счёт стоит. Видна обоим; касание открывает правку.
class CounterPausedChip extends StatelessWidget {
  const CounterPausedChip({super.key, required this.cs, required this.pause, required this.onTap});

  final ColorScheme cs;
  final CounterPause pause;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: cs.secondaryContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.pause_circle_rounded, size: 18, color: cs.onSecondaryContainer),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  pausedSinceText(pause),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 13.5, fontWeight: FontWeight.w600, color: cs.onSecondaryContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
