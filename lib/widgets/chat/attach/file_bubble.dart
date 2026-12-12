import 'dart:math' as math;

import 'package:flutter/material.dart';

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

/// Файл в ленте — экран 4 макета: плитка с ярлыком, имя, вес. Пока файл
/// качается, вместо ярлыка кольцо с долей.
class FileBubble extends StatelessWidget {
  const FileBubble({
    super.key,
    required this.att,
    required this.foreground,
    required this.onOpen,
    this.progress,
  });

  final ChatAttachment att;
  final Color foreground;
  final VoidCallback onOpen;

  /// Доля скачанного или отправленного 0..1; null — файл на месте.
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final badge = fileBadgeOf(att.name);
    final size = att.size > 0 ? storageSizeLabel(att.size, LocaleService.instance.language.code) : '';
    final p = progress;
    return Semantics(
      button: true,
      label: att.name,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: foreground.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: p != null
                      ? SizedBox(
                          key: const ValueKey('file-progress'),
                          width: 28,
                          height: 28,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(end: p.clamp(0.0, 1.0)),
                            duration: const Duration(milliseconds: 320),
                            curve: Curves.easeOutCubic,
                            builder: (_, v, _) => CircularProgressIndicator(
                              value: math.max(v, 0.02),
                              strokeWidth: 3,
                              color: foreground,
                              backgroundColor: foreground.withValues(alpha: 0.18),
                            ),
                          ),
                        )
                      : badge.isEmpty
                          ? Icon(Icons.description_rounded, color: foreground, key: const ValueKey('file-icon'))
                          : FittedBox(
                              key: const ValueKey('file-badge'),
                              fit: BoxFit.scaleDown,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Text(
                                  badge,
                                  style: TextStyle(
                                    fontFamily: ProfileTheme.bodyFont,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                    color: foreground,
                                  ),
                                ),
                              ),
                            ),
                ),
              ),
              const SizedBox(width: 12),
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
                    if (size.isNotEmpty)
                      Text(
                        size,
                        style: TextStyle(
                          fontFamily: ProfileTheme.bodyFont,
                          fontSize: 12.5,
                          color: foreground.withValues(alpha: 0.7),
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
