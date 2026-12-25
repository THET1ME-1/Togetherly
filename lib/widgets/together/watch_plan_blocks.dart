import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/room_video.dart';
import '../../services/watch_history_service.dart';
import '../app_sheet.dart';

/// Блоки «Продолжить» и «Что посмотрим» экрана «Смотрим» (TOG-126).

const _onest = TextStyle(fontFamily: 'Onest', letterSpacing: 0);

/// Вторая кнопка листа. Тема красит заливкой и тональную кнопку, поэтому
/// цвета названы прямо: рядом с главной должна быть одна яркая.
ButtonStyle quietButton(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return FilledButton.styleFrom(
    minimumSize: const Size.fromHeight(56),
    backgroundColor: cs.secondaryContainer,
    foregroundColor: cs.onSecondaryContainer,
  );
}

/// Обложка ролика; нет или не загрузилась — тональный кадр со значком.
class WatchThumb extends StatelessWidget {
  const WatchThumb({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final empty = ColoredBox(
      color: cs.surfaceContainerHighest,
      child: Center(child: Icon(Icons.play_arrow_rounded, size: 30, color: cs.onSurfaceVariant)),
    );
    if (url.isEmpty) return empty;
    return Image.network(url, fit: BoxFit.cover, cacheWidth: 480, errorBuilder: (_, _, _) => empty);
  }
}

/// «Продолжить · 1:12:03» — недосмотренное одним касанием.
class WatchResumeCard extends StatelessWidget {
  const WatchResumeCard({super.key, required this.entry, required this.onTap});

  final WatchEntry entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final seen = entry.length > 0 ? (entry.resumeAt / entry.length).clamp(0.0, 1.0) : null;
    return Material(
      color: cs.secondaryContainer,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(width: 104, height: 64, child: WatchThumb(url: entry.thumb)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${trKey('wl.resume')} · ${entry.resumeLabel}',
                      style: _onest.copyWith(fontSize: 14, fontWeight: FontWeight.w700, color: cs.onSecondaryContainer),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      entry.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _onest.copyWith(fontSize: 13, color: cs.onSecondaryContainer.withValues(alpha: 0.85)),
                    ),
                    if (seen != null) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: seen,
                          minHeight: 4,
                          color: cs.primary,
                          backgroundColor: cs.onSecondaryContainer.withValues(alpha: 0.16),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.play_arrow_rounded, size: 28, color: cs.onSecondaryContainer),
            ],
          ),
        ),
      ),
    );
  }
}

/// Лента «Что посмотрим»: первой стоит «Добавить», дальше ролики.
class WatchPlanStrip extends StatelessWidget {
  const WatchPlanStrip({super.key, required this.items, required this.onAdd, required this.onTap});

  final List<WatchEntry> items;
  final VoidCallback onAdd;
  final void Function(WatchEntry entry) onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Подпись в две строки растёт со шрифтом телефона, и лента вместе с ней.
    // Строка округляется вверх до целой точки, поэтому сверху ещё запас.
    final caption = (MediaQuery.textScalerOf(context).scale(13) * 1.3).ceilToDouble() * 2 + 2;
    return SizedBox(
      height: 90 + 8 + caption,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) => i == 0
            ? _card(
                key: const ValueKey('watch-plan-add'),
                onTap: onAdd,
                picture: ColoredBox(
                  color: cs.primaryContainer,
                  child: Center(child: Icon(Icons.add_rounded, size: 32, color: cs.onPrimaryContainer)),
                ),
                label: trKey('wl.add'),
                color: cs.onSurface,
              )
            : _card(
                key: ValueKey('watch-plan-${items[i - 1].id}'),
                onTap: () => onTap(items[i - 1]),
                picture: WatchThumb(url: items[i - 1].thumb),
                label: items[i - 1].label,
                color: cs.onSurface,
              ),
      ),
    );
  }

  Widget _card({
    required Key key,
    required VoidCallback onTap,
    required Widget picture,
    required String label,
    required Color color,
  }) =>
      SizedBox(
        key: key,
        width: 152,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: SizedBox(width: 152, height: 90, child: picture),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _onest.copyWith(fontSize: 13, height: 1.3, color: color),
              ),
            ],
          ),
        ),
      );
}

/// Лист «Ссылка на видео». Возвращает ссылки, которые комната играет: их
/// можно вставить сразу несколько.
Future<List<String>?> showAddToPlanSheet(BuildContext context) =>
    showAppSheet<List<String>>(context, builder: (_) => const _AddToPlanSheet());

class _AddToPlanSheet extends StatefulWidget {
  const _AddToPlanSheet();

  @override
  State<_AddToPlanSheet> createState() => _AddToPlanSheetState();
}

class _AddToPlanSheetState extends State<_AddToPlanSheet> {
  final _link = TextEditingController();
  bool _bad = false;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _submit() {
    final urls = roomVideoLinks(_link.text);
    if (urls.isEmpty) {
      setState(() => _bad = true);
      return;
    }
    Navigator.of(context).pop(urls);
  }

  @override
  Widget build(BuildContext context) {
    return SheetScaffold(
      title: trKey('wl.plan'),
      bottom: SizedBox(
        width: double.infinity,
        height: 56,
        child: FilledButton(onPressed: _submit, child: Text(trKey('wl.add'))),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: TextField(
          key: const ValueKey('watch-plan-link'),
          controller: _link,
          autofocus: true,
          keyboardType: TextInputType.multiline,
          minLines: 1,
          maxLines: 5,
          onChanged: (_) {
            if (_bad) setState(() => _bad = false);
          },
          decoration: InputDecoration(
            labelText: trKey('wl.link'),
            helperText: trKey('wl.linkHint'),
            errorText: _bad ? trKey('wl.bad') : null,
            errorMaxLines: 2,
            filled: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          ),
        ),
      ),
    );
  }
}

/// Что сделать с роликом из списка.
enum PlanAction { watch, evening, remove }

Future<PlanAction?> showPlanSheet(BuildContext context, WatchEntry entry) {
  return showAppSheet<PlanAction>(
    context,
    builder: (ctx) {
      void pick(PlanAction action) => Navigator.of(ctx).pop(action);
      return SheetScaffold(
        title: entry.label,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                key: const ValueKey('plan-watch'),
                onPressed: () => pick(PlanAction.watch),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(trKey('wi.call'), textAlign: TextAlign.center),
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                key: const ValueKey('plan-evening'),
                onPressed: () => pick(PlanAction.evening),
                style: quietButton(ctx),
                icon: const Icon(Icons.event_rounded),
                label: Text(trKey('wl.evening'), textAlign: TextAlign.center),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('plan-remove'),
                onPressed: () => pick(PlanAction.remove),
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: Text(trKey('wl.remove'), textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      );
    },
  );
}
