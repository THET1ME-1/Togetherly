import 'package:flutter/material.dart';

import '../../../dict_strings.dart' show trKey;
import '../../../models/chat_attachment.dart';
import '../../../services/voice_player_service.dart';
import '../../../theme/profile_theme.dart';
import '../../storage_image.dart';
import '../chat_haptics.dart';

String _clock(int ms) {
  final s = (ms / 1000).round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Песня или аудиофайл в ленте — экран 5 макета: обложка с кнопкой, название,
/// исполнитель, полоса прослушанного (касание — перемотка). У песни из поиска
/// играет отрывок, «Слушать полностью» ведёт в музыкальный сервис.
class AudioBubble extends StatelessWidget {
  const AudioBubble({
    super.key,
    required this.att,
    required this.messageId,
    required this.foreground,
    required this.accent,
    required this.onPlay,
    required this.onOpenLink,
  });

  final ChatAttachment att;
  final String messageId;
  final Color foreground;
  final Color accent;
  final VoidCallback onPlay;
  final ValueChanged<Uri> onOpenLink;

  String get _title => att.title.isNotEmpty ? att.title : att.name;

  String _subtitle(VoicePlayback? st, int total) {
    final playing = st != null && st.position > Duration.zero;
    if (!playing && att.kind == ChatAttachKind.song) {
      final t = _clock(total);
      return att.artist.isEmpty
          ? trKey('ca.excerpt').replaceAll('{t}', t)
          : trKey('ca.excerptBy').replaceAll('{artist}', att.artist).replaceAll('{t}', t);
    }
    final time = playing ? '${_clock(st.position.inMilliseconds)} / ${_clock(total)}' : _clock(total);
    return att.artist.isEmpty ? time : '${att.artist} · $time';
  }

  @override
  Widget build(BuildContext context) {
    final link = Uri.tryParse(att.link);
    return ListenableBuilder(
      listenable: VoicePlayerService.instance,
      builder: (context, _) {
        final player = VoicePlayerService.instance;
        final st = player.isCurrent(messageId) ? player.state : null;
        final playing = st?.playing ?? false;
        final loading = st?.loading ?? false;
        final total = st != null && st.duration > Duration.zero ? st.duration.inMilliseconds : att.ms;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _Cover(
                  key: const ValueKey('audio-play'),
                  cover: att.cover,
                  playing: playing,
                  loading: loading,
                  foreground: foreground,
                  onTap: () {
                    ChatHaptics.tap();
                    onPlay();
                  },
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: ProfileTheme.bodyFont,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: foreground,
                        ),
                      ),
                      // «Сансара · отрывок 0:30»; во время игры — сколько
                      // прослушано, полоса ниже ведёт дальше.
                      Text(
                        _subtitle(st, total),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: ProfileTheme.bodyFont,
                          fontSize: 12.5,
                          color: foreground.withValues(alpha: 0.8),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 5),
                      _Progress(
                        value: st?.progress ?? 0,
                        foreground: foreground,
                        onSeek: st == null ? null : (f) => player.seekFraction(messageId, f),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (att.kind == ChatAttachKind.song && link != null && link.hasScheme) ...[
              const SizedBox(height: 8),
              Material(
                color: foreground.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    ChatHaptics.tap();
                    onOpenLink(link);
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.open_in_new_rounded, size: 16, color: foreground),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            trKey('ca.listenFull'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: ProfileTheme.bodyFont,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: foreground,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({
    super.key,
    required this.cover,
    required this.playing,
    required this.loading,
    required this.foreground,
    required this.onTap,
  });

  final String cover;
  final bool playing;
  final bool loading;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: trKey(playing ? 'ca.pause' : 'ca.play'),
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 58,
          height: 58,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Тёмная плитка, как в макете: белый значок читается на любом
                // пузыре.
                const ColoredBox(color: Color(0xFF3A2528)),
                if (cover.isNotEmpty)
                  StorageImage(
                    imageUrl: cover,
                    fit: BoxFit.cover,
                    memCacheWidth: 168,
                    placeholder: (_, _) => const SizedBox.shrink(),
                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                  ),
                // На обложке кнопка — тёмный кружок; без обложки — крупный
                // значок прямо на тёмной плитке.
                Center(
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: cover.isEmpty
                        ? null
                        : const BoxDecoration(color: Color(0x8C000000), shape: BoxShape.circle),
                    child: loading
                        ? const Padding(
                            padding: EdgeInsets.all(9),
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                            child: Icon(
                              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              key: ValueKey(playing),
                              color: Colors.white,
                              size: cover.isEmpty ? 28 : 22,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.value, required this.foreground, this.onSeek});
  final double value;
  final Color foreground;
  final ValueChanged<double>? onSeek;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: onSeek == null
              ? null
              : (d) => onSeek!((d.localPosition.dx / box.maxWidth).clamp(0.0, 1.0)),
          child: SizedBox(
            height: 14,
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: value,
                  minHeight: 3,
                  color: foreground,
                  backgroundColor: foreground.withValues(alpha: 0.2),
                ),
              ),
            ),
          ),
        ),
      );
}
