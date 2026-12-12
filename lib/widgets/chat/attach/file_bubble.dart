import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../dict_strings.dart' show trKey;
import '../../../models/chat_attachment.dart';
import '../../../services/locale_service.dart';
import '../../../services/offline/storage_usage.dart' show storageSizeLabel;
import '../../../theme/profile_theme.dart';

/// Ярлык файла по расширению: «PDF», «DOCX». Длинное режется до четырёх букв.
String fileBadgeOf(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return '';
  final ext = name.substring(dot + 1).toUpperCase();
  return ext.length > 4 ? ext.substring(0, 4) : ext;
}

/// Значок и его цвет по типу файла, как в макете (PDF — красный).
(IconData, Color) fileIconOf(String name, String mime) {
  final ext = fileBadgeOf(name).toLowerCase();
  final m = mime.toLowerCase();
  if (ext == 'pdf' || m == 'application/pdf') return (Icons.picture_as_pdf_rounded, const Color(0xFFC3343F));
  if (m.startsWith('image/') || const {'jpg', 'jpeg', 'png', 'heic', 'heif', 'webp', 'gif', 'dng', 'raw'}.contains(ext)) {
    return (Icons.image_rounded, const Color(0xFF2F7A3B));
  }
  if (m.startsWith('video/') || const {'mp4', 'mov', 'm4v', 'mkv', 'avi', 'webm'}.contains(ext)) {
    return (Icons.movie_rounded, const Color(0xFF6A44A8));
  }
  if (m.startsWith('audio/') || const {'mp3', 'm4a', 'ogg', 'wav', 'flac', 'aac'}.contains(ext)) {
    return (Icons.audio_file_rounded, const Color(0xFF9A5B00));
  }
  if (const {'zip', 'rar', '7z', 'tar', 'gz'}.contains(ext)) return (Icons.folder_zip_rounded, const Color(0xFF6B5F60));
  if (const {'xls', 'xlsx', 'csv', 'ods'}.contains(ext)) return (Icons.table_chart_rounded, const Color(0xFF2F7A3B));
  return (Icons.description_rounded, const Color(0xFF3B5BA5));
}

/// Файл в ленте — экран 5 макета: значок типа на светлой плитке, имя,
/// «2,4 МБ · PDF · открыть». Пока файл уходит — крестик в кольце и
/// «48 из 212 МБ · без сжатия»; пока качается — кольцо и «48 из 212 МБ».
class FileBubble extends StatelessWidget {
  const FileBubble({
    super.key,
    required this.att,
    required this.foreground,
    required this.onOpen,
    this.progress,
    this.sending = false,
    this.onCancel,
  });

  final ChatAttachment att;
  final Color foreground;
  final VoidCallback onOpen;

  /// Доля скачанного или отправленного 0..1; null — файл на месте.
  final double? progress;

  /// Своё ещё уходит: в плитке крестик отмены.
  final bool sending;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final lang = LocaleService.instance.language.code;
    final badge = fileBadgeOf(att.name);
    final (icon, iconColor) = fileIconOf(att.name, att.mime);
    final p = progress;
    // На своём (тёмном) пузыре плитка полупрозрачная, на светлом — белая.
    final onDark = foreground.computeLuminance() > 0.5;
    final tileBg = onDark ? Colors.white.withValues(alpha: 0.22) : Colors.white;
    final glyph = onDark ? Colors.white : iconColor;

    String sub;
    if (p != null && att.size > 0) {
      final total = storageSizeLabel(att.size, lang);
      final unit = total.split(' ').last;
      final done = storageSizeLabel((att.size * p.clamp(0.0, 1.0)).round(), lang);
      final doneNum = done.endsWith(unit) ? done.substring(0, done.length - unit.length).trim() : done;
      sub = trKey('ca.bytesOf').replaceAll('{done}', doneNum).replaceAll('{total}', total);
      if (sending) sub = trKey('ca.fileSendingLine').replaceAll('{progress}', sub);
    } else {
      final meta = [
        if (att.size > 0) storageSizeLabel(att.size, lang),
        if (badge.isNotEmpty) badge,
      ].join(' · ');
      sub = meta.isEmpty ? trKey('ca.open1') : trKey('ca.fileMetaLine').replaceAll('{meta}', meta);
    }

    Widget tile = Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tileBg, borderRadius: BorderRadius.circular(14)),
      child: p == null
          ? Icon(icon, color: glyph, key: const ValueKey('file-icon'))
          : Stack(
              key: const ValueKey('file-progress'),
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 34,
                  height: 34,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: p.clamp(0.0, 1.0)),
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => CircularProgressIndicator(
                      value: math.max(v, 0.02),
                      strokeWidth: 3,
                      color: glyph,
                      backgroundColor: glyph.withValues(alpha: 0.25),
                    ),
                  ),
                ),
                Icon(sending ? Icons.close_rounded : Icons.download_rounded, size: 18, color: glyph),
              ],
            ),
    );
    if (sending && onCancel != null) {
      tile = Semantics(
        button: true,
        label: trKey('ca.cancelSend'),
        child: GestureDetector(key: const ValueKey('file-cancel'), onTap: onCancel, child: tile),
      );
    }

    return Semantics(
      button: true,
      label: att.name,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: sending ? null : onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              tile,
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      att.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: ProfileTheme.bodyFont,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: foreground,
                      ),
                    ),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: ProfileTheme.bodyFont,
                        fontSize: 12.5,
                        color: foreground.withValues(alpha: 0.75),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
