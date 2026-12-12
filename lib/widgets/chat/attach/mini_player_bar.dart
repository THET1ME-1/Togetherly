import 'package:flutter/material.dart';

import '../../../dict_strings.dart' show trKey;
import '../../../services/voice_player_service.dart';
import '../../../theme/profile_theme.dart';
import '../../storage_image.dart';
import '../chat_haptics.dart';

/// Мини-плеер под шапкой чата — экран 5 макета. Виден, пока играет песня или
/// аудиофайл из скрепки; голосовые его не показывают. Появляется и уходит
/// мягко: высота и прозрачность за 260 мс.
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
    final show = playback.isTrack;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: !show
          ? const SizedBox(width: double.infinity)
          : Container(
              key: const ValueKey('mini-player'),
              width: double.infinity,
              color: cs.surfaceContainerHigh,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 36,
                            height: 36,
                            child: playback.cover.isEmpty
                                ? ColoredBox(
                                    color: cs.primaryContainer,
                                    child: Icon(Icons.music_note_rounded, size: 20, color: cs.onPrimaryContainer),
                                  )
                                : StorageImage(
                                    imageUrl: playback.cover,
                                    fit: BoxFit.cover,
                                    memCacheWidth: 108,
                                    placeholder: (_, _) => ColoredBox(color: cs.primaryContainer),
                                    errorWidget: (_, _, _) => ColoredBox(color: cs.primaryContainer),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onTapTrack,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  playback.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: ProfileTheme.bodyFont,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurface,
                                  ),
                                ),
                                if (playback.artist.isNotEmpty)
                                  Text(
                                    playback.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: ProfileTheme.bodyFont,
                                      fontSize: 12.5,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: trKey(playback.playing ? 'ca.pause' : 'ca.play'),
                          onPressed: () {
                            ChatHaptics.tap();
                            onToggle?.call();
                          },
                          icon: Icon(
                            playback.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: cs.primary,
                          ),
                        ),
                        IconButton(
                          tooltip: trKey('ca.close'),
                          onPressed: () {
                            ChatHaptics.close();
                            onClose?.call();
                          },
                          icon: Icon(Icons.close_rounded, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  LinearProgressIndicator(
                    value: playback.progress,
                    minHeight: 2,
                    color: cs.primary,
                    backgroundColor: Colors.transparent,
                  ),
                ],
              ),
            ),
    );
  }
}
