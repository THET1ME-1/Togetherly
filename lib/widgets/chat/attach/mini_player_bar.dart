import 'package:flutter/material.dart';

import '../../../dict_strings.dart' show trKey;
import '../../../services/voice_player_service.dart';
import '../../../theme/profile_theme.dart';
import '../chat_haptics.dart';

String _clock(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Мини-плеер под шапкой чата — экран 5 макета: тёплая карточка с паузой,
/// «Исполнитель — Песня» и «Играет из чата · 0:12 из 0:30». Виден, пока
/// играет песня или аудиофайл из скрепки; голосовые его не показывают.
/// Появляется и уходит мягко: высота за 260 мс.
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.playback,
    this.onToggle,
    this.onClose,
    this.onTapTrack,
    this.scheme,
  });

  final VoicePlayback playback;
  final VoidCallback? onToggle;
  final VoidCallback? onClose;

  /// Касание названия — прокрутить ленту к сообщению.
  final VoidCallback? onTapTrack;
  final ColorScheme? scheme;

  @override
  Widget build(BuildContext context) {
    final cs = scheme ?? Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    // Тот же тёплый тон, что у пункта «Песня» в листе скрепки.
    final bg = HSLColor.fromAHSL(1, 35, dark ? 0.32 : 0.7, dark ? 0.24 : 0.88).toColor();
    final ink = HSLColor.fromAHSL(1, 35, dark ? 0.55 : 0.75, dark ? 0.78 : 0.3).toColor();
    final p = playback;
    final title = p.artist.isEmpty ? p.title : '${p.artist} — ${p.title}';
    final sub = trKey('ca.playingFromChat')
        .replaceAll('{pos}', _clock(p.position))
        .replaceAll('{total}', _clock(p.duration));
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: !p.isTrack
          ? const SizedBox(width: double.infinity)
          : Padding(
              key: const ValueKey('mini-player'),
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
              child: Material(
                color: bg,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: onTapTrack,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(2, 2, 2, 2),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: trKey(p.playing ? 'ca.pause' : 'ca.play'),
                          onPressed: () {
                            ChatHaptics.tap();
                            onToggle?.call();
                          },
                          icon: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: ink),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: ProfileTheme.bodyFont,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurface,
                                ),
                              ),
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: ProfileTheme.bodyFont,
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: trKey('ca.close'),
                          onPressed: () {
                            ChatHaptics.close();
                            onClose?.call();
                          },
                          icon: Icon(Icons.close_rounded, size: 20, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
