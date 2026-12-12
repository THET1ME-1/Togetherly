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

  Future<void> _measure() async {
    final sizes = await StorageUsage.instance.measure();
    if (mounted) setState(() => _sizes = sizes);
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
    if (!mounted) return;
    setState(() {
      _clearing.removeAll(buckets);
      _sizes = sizes;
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
          _part(
            context,
            bucket: StorageBucket.chatFiles,
            icon: Icons.description_rounded,
            title: trKey('mem.chatFiles'),
            hint: trKey('mem.chatFilesHint'),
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
      ],
    );
  }
}
