import 'package:flutter/material.dart';

import '../../dict_strings.dart';
import '../../services/locale_service.dart';
import '../../services/offline/storage_usage.dart';
import '../common/app_dialog.dart';
import '../settings_scaffold.dart';
import 'chat_storage_section.dart';

String _size(int bytes) =>
    storageSizeLabel(bytes, LocaleService.instance.language.code);

/// Строка «Память телефона» в разделе «Данные»: подпись — сколько занято.
///
/// Считает при появлении, а после очистки на экране памяти берёт свежий
/// итог из [StorageUsage.total] сама, без повторного обхода папок.
class StorageSettingsRow extends StatefulWidget {
  const StorageSettingsRow({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<StorageSettingsRow> createState() => _StorageSettingsRowState();
}

class _StorageSettingsRowState extends State<StorageSettingsRow> {
  @override
  void initState() {
    super.initState();
    StorageUsage.instance.measure();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int?>(
      valueListenable: StorageUsage.instance.total,
      builder: (context, total, _) => SettingsRow(
        key: const ValueKey('settings-storage'),
        icon: Icons.sd_storage_rounded,
        title: trKey('mem.title'),
        subtitle: total == null
            ? trKey('mem.counting')
            : trKey('mem.used').replaceAll('{size}', _size(total)),
        trailing: const SettingsChevron(),
        onTap: widget.onTap,
      ),
    );
  }
}

/// Экран «Память телефона»: фото и картинки, видео и голосовые, у каждой
/// части свой размер и своя очистка, ниже — «Очистить всё».
///
/// Стирается только скачанное из сети, поэтому подтверждение говорит одно:
/// без интернета эти файлы не откроются, пока не скачаются снова.
class StorageSettingsBody extends StatefulWidget {
  const StorageSettingsBody({super.key, this.showChat = true});

  /// Раздел чата (автозагрузка, срок, качество). В тестах экрана без prefs
  /// его можно убрать.
  final bool showChat;

  @override
  State<StorageSettingsBody> createState() => _StorageSettingsBodyState();
}

class _StorageSettingsBodyState extends State<StorageSettingsBody> {
  Map<StorageBucket, int>? _sizes;

  // Части, которые сейчас стираются: у них вместо размера крутится круг.
  final Set<StorageBucket> _clearing = {};

  @override
  void initState() {
    super.initState();
    _measure();
  }

  ChatStorageBreakdown? _breakdown;

  Future<void> _measure() async {
    final sizes = await StorageUsage.instance.measure();
    final breakdown = await StorageUsage.instance.chatBreakdown();
    if (mounted) {
      setState(() {
        _sizes = sizes;
        _breakdown = breakdown;
      });
    }
  }

  int _sizeOf(Iterable<StorageBucket> buckets) =>
      buckets.fold(0, (sum, bucket) => sum + (_sizes?[bucket] ?? 0));

  Future<void> _clear(List<StorageBucket> buckets, String title) async {
    final size = _sizeOf(buckets);
    if (_sizes == null || size == 0 || _clearing.isNotEmpty) return;
    final ok = await AppDialog.confirm(
      context,
      title: title,
      message: trKey('mem.confirm').replaceAll('{size}', _size(size)),
      confirmLabel: trKey('mem.clear'),
      destructive: true,
      icon: Icons.delete_sweep_rounded,
    );
    if (!ok || !mounted) return;

    setState(() => _clearing.addAll(buckets));
    final freed = await StorageUsage.instance.clear(buckets);
    final sizes = await StorageUsage.instance.measure();
    final breakdown = await StorageUsage.instance.chatBreakdown();
    if (!mounted) return;
    setState(() {
      _clearing.removeAll(buckets);
      _sizes = sizes;
      _breakdown = breakdown;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(trKey('mem.freed').replaceAll('{size}', _size(freed))),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _amount(BuildContext context, List<StorageBucket> buckets) {
    final scheme = Theme.of(context).colorScheme;
    if (_sizes == null || buckets.any(_clearing.contains)) {
      return const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    final size = _sizeOf(buckets);
    return Text(
      size == 0 ? trKey('mem.empty') : _size(size),
      style: TextStyle(
        fontFamily: 'Onest',
        fontSize: 14,
        fontWeight: FontWeight.w600,
        fontVariations: const [FontVariation('wght', 600)],
        color: scheme.onSurfaceVariant,
      ),
    );
  }

  Widget _part(
    BuildContext context, {
    required StorageBucket bucket,
    required IconData icon,
    required String title,
    required String hint,
  }) {
    return SettingsRow(
      key: ValueKey('storage-${bucket.name}'),
      icon: icon,
      title: title,
      subtitle: hint,
      trailing: _amount(context, [bucket]),
      onTap: () => _clear([bucket], title),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const all = StorageBucket.values;
    final total = _sizeOf(all);
    final hasAny = _sizes != null && total > 0;
    final showChat = widget.showChat;

    final chatSize = _sizeOf(const [StorageBucket.chat]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Сколько занято и сколько из этого чат, полосой по видам.
        _UsageCard(total: _sizes == null ? null : total, chat: chatSize, breakdown: _breakdown),
        const SizedBox(height: 16),
        SettingsGroup([
          _part(
            context,
            bucket: StorageBucket.pictures,
            icon: Icons.photo_library_rounded,
            title: trKey('mem.pictures'),
            hint: trKey('mem.picturesHint'),
          ),
          _part(
            context,
            bucket: StorageBucket.media,
            icon: Icons.video_library_rounded,
            title: trKey('mem.media'),
            hint: trKey('mem.mediaHint'),
          ),
        ]),
        const SizedBox(height: 20),
        SettingsGroup([
          SettingsRow(
            key: const ValueKey('storage-all'),
            icon: Icons.delete_sweep_rounded,
            title: trKey('mem.clearAll'),
            subtitle: _sizes == null
                ? trKey('mem.counting')
                : trKey('mem.used').replaceAll('{size}', _size(total)),
            iconBg: hasAny ? scheme.errorContainer : null,
            iconFg: hasAny ? scheme.onErrorContainer : null,
            titleColor: hasAny ? scheme.error : scheme.onSurfaceVariant,
            onTap: () => _clear(all, trKey('mem.clearAll')),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            trKey('mem.note'),
            style: TextStyle(
              fontFamily: 'Onest',
              fontSize: 13,
              height: 1.35,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        // Чат: сколько держать скачанное, что качать сразу, как отправлять.
        if (showChat) const ChatStorageSection(),
        const SizedBox(height: 20),
        FilledButton.tonal(
          key: const ValueKey('storage-clear-chat'),
          onPressed: _sizes == null || chatSize == 0 || _clearing.isNotEmpty
              ? null
              : () => _clear(const [StorageBucket.chat], trKey('mem.clearChatTitle')),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.errorContainer,
            foregroundColor: scheme.onErrorContainer,
            minimumSize: const Size.fromHeight(52),
            textStyle: const TextStyle(fontFamily: 'Onest', fontSize: 15, fontWeight: FontWeight.w700),
          ),
          child: Text(trKey('mem.clearChat').replaceAll('{size}', _size(chatSize))),
        ),
      ],
    );
  }
}

/// Карточка сверху: «Занято 512 МБ · из них чат 340», полоса по видам
/// чата и подписи с размерами.
class _UsageCard extends StatelessWidget {
  const _UsageCard({required this.total, required this.chat, required this.breakdown});
  final int? total;
  final int chat;
  final ChatStorageBreakdown? breakdown;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final b = breakdown;
    final t = total;
    final parts = [
      (trKey('mem.chatPhotos'), b?.photos ?? 0, cs.primary),
      (trKey('mem.chatVideos'), b?.videos ?? 0, cs.tertiary),
      (trKey('mem.chatFilesShort'), b?.files ?? 0, const Color(0xFF3B5BA5)),
      (trKey('mem.chatSongs'), b?.songs ?? 0, const Color(0xFF9A5B00)),
    ];
    final text = TextStyle(fontFamily: 'Onest', color: cs.onSurface);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  t == null ? trKey('mem.counting') : trKey('mem.usedShort').replaceAll('{size}', _size(t)),
                  style: text.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              if (t != null)
                Text(trKey('mem.chatPart').replaceAll('{size}', _size(chat)),
                    style: text.copyWith(fontSize: 12.5, color: cs.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 10,
              child: ColoredBox(
                color: cs.surfaceContainerHighest,
                child: Row(
                  children: [
                    for (final (_, size, color) in parts)
                      if (t != null && t > 0 && size > 0)
                        Expanded(
                          flex: (size * 1000 ~/ t).clamp(1, 1000),
                          child: ColoredBox(color: color),
                        ),
                    if (t != null && t > 0)
                      Expanded(
                        flex: ((t - parts.fold<int>(0, (s, x) => s + x.$2)) * 1000 ~/ t).clamp(0, 1000),
                        child: const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              for (final (label, size, color) in parts)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
                    ),
                    const SizedBox(width: 6),
                    Text('$label ${_size(size)}', style: text.copyWith(fontSize: 13)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(trKey('mem.chatNote'),
              style: text.copyWith(fontSize: 12.5, height: 1.35, color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}
