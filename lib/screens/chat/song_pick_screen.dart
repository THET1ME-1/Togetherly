import 'dart:async';

import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../services/chat/song_search.dart';
import '../../services/voice_player_service.dart';
import '../../theme/profile_theme.dart';
import '../../widgets/chat/chat_haptics.dart';
import '../../widgets/storage_image.dart';

typedef SongSearchFn = Future<List<FoundSong>> Function(String query);

/// Что выбрали: песню из поиска или «Выбрать аудиофайл» с телефона.
class SongPickResult {
  const SongPickResult.song(FoundSong this.song) : audioFile = false;
  const SongPickResult.audioFile()
      : song = null,
        audioFile = true;
  final FoundSong? song;
  final bool audioFile;
}

String _clock(int ms) {
  final s = (ms / 1000).round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Выбор песни — экран 6 макета: поиск по iTunes и Deezer (или вставленная
/// ссылка из Spotify, Яндекс Музыки, Apple Music, Deezer), касание строки
/// включает отрывок и показывает «Отправить», внизу — аудиофайл с телефона.
Future<SongPickResult?> openSongPick(BuildContext context, {SongSearchFn? search, ColorScheme? scheme, bool preview = true}) {
  return Navigator.of(context).push<SongPickResult>(PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => SongPickScreen(search: search, scheme: scheme, preview: preview),
    transitionsBuilder: (_, anim, _, child) {
      final a = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(a),
          child: child,
        ),
      );
    },
  ));
}

class SongPickScreen extends StatefulWidget {
  const SongPickScreen({super.key, this.search, this.scheme, this.preview = true});
  final SongSearchFn? search;
  final ColorScheme? scheme;

  /// Играть отрывок по касанию. В тестах плеера нет.
  final bool preview;

  @override
  State<SongPickScreen> createState() => _SongPickScreenState();
}

class _SongPickScreenState extends State<SongPickScreen> {
  static const _previewId = 'song-pick-preview';
  final _query = TextEditingController();
  final _searcher = SongSearch();
  Timer? _debounce;
  List<FoundSong>? _found;
  bool _loading = false;
  int _asked = 0;
  FoundSong? _chosen;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    if (VoicePlayerService.instance.isCurrent(_previewId)) VoicePlayerService.instance.stop();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(q));
  }

  Future<void> _run(String q) async {
    final my = ++_asked;
    if (q.trim().length < 2) {
      setState(() {
        _found = null;
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    final country = WidgetsBinding.instance.platformDispatcher.locale.countryCode?.toLowerCase() ?? 'us';
    final custom = widget.search;
    final res = custom != null
        ? await custom(q.trim())
        : (isSongLink(q) ? await _searcher.byLink(q, country: country) : await _searcher.search(q.trim(), country: country));
    if (!mounted || my != _asked) return;
    setState(() {
      _found = res;
      _loading = false;
    });
  }

  /// Касание строки: эта песня выбрана и играет её отрывок; повторно — пауза.
  Future<void> _choose(FoundSong s) async {
    ChatHaptics.tap();
    final player = VoicePlayerService.instance;
    if (identical(_chosen, s)) {
      if (widget.preview) await player.toggle(messageId: _previewId, url: s.preview);
      setState(() {});
      return;
    }
    setState(() => _chosen = s);
    if (!widget.preview) return;
    var url = s.preview;
    if (needsFreshPreview(s)) url = await _searcher.freshPreview(s.link) ?? url;
    await player.stop();
    await player.toggle(messageId: _previewId, url: url, title: s.title, artist: s.artist, cover: s.cover);
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.scheme ?? Theme.of(context).colorScheme;
    final text = TextStyle(fontFamily: ProfileTheme.bodyFont, color: cs.onSurface);
    final found = _found;
    final dark = cs.brightness == Brightness.dark;
    final amber = HSLColor.fromAHSL(1, 35, dark ? 0.32 : 0.95, dark ? 0.22 : 0.88).toColor();
    final amberInk = HSLColor.fromAHSL(1, 35, 0.75, dark ? 0.78 : 0.3).toColor();

    Widget message(String key) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Text(trKey(key),
              textAlign: TextAlign.center, style: text.copyWith(fontSize: 15, color: cs.onSurfaceVariant, height: 1.4)),
        );

    return Theme(
      data: Theme.of(context).copyWith(colorScheme: cs),
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Material(
                      color: cs.surfaceContainerHigh,
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: trKey('ca.close'),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.arrow_back_rounded, color: cs.onSurface),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(trKey('ca.song'),
                        style: TextStyle(
                            fontFamily: ProfileTheme.displayFont,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface)),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(24)),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 20, color: cs.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _query,
                          autofocus: true,
                          onChanged: _onChanged,
                          textInputAction: TextInputAction.search,
                          onSubmitted: _run,
                          cursorColor: cs.primary,
                          style: text.copyWith(fontSize: 15),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: trKey('ca.songHint'),
                            hintStyle: text.copyWith(fontSize: 15, color: cs.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                  child: Text(trKey('ca.songLinkHint'), style: text.copyWith(fontSize: 12.5, color: cs.onSurfaceVariant)),
                ),
                // Полоса только на время поиска: бегущая под нулевой
                // прозрачностью всё равно просила бы кадр каждые 8 мс.
                SizedBox(
                  height: 2,
                  child: _loading
                      ? LinearProgressIndicator(minHeight: 2, color: cs.primary, backgroundColor: Colors.transparent)
                      : null,
                ),
                Expanded(
                  child: found == null
                      ? Align(alignment: Alignment.topCenter, child: message('ca.songEmpty'))
                      : found.isEmpty
                          ? Align(alignment: Alignment.topCenter, child: message('ca.songNothing'))
                          : ListenableBuilder(
                              listenable: VoicePlayerService.instance,
                              builder: (context, _) => ListView.builder(
                                padding: const EdgeInsets.only(top: 4),
                                itemCount: found.length,
                                itemBuilder: (context, i) {
                                  final s = found[i];
                                  final p = VoicePlayerService.instance;
                                  final chosen = identical(_chosen, s);
                                  final playing = chosen &&
                                      (!widget.preview ||
                                          (p.isCurrent(_previewId) && (p.state.playing || p.state.loading)));
                                  return _SongRow(
                                    song: s,
                                    chosen: chosen,
                                    playing: playing,
                                    scheme: cs,
                                    highlight: amber,
                                    onTap: () => _choose(s),
                                    onSend: () {
                                      ChatHaptics.send();
                                      Navigator.of(context).pop(SongPickResult.song(s));
                                    },
                                  );
                                },
                              ),
                            ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                  child: Text(trKey('ca.fromPhone').toUpperCase(),
                      style: text.copyWith(
                          fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: 0.5, color: cs.onSurfaceVariant)),
                ),
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(22),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: () {
                      ChatHaptics.tap();
                      Navigator.of(context).pop(const SongPickResult.audioFile());
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(14)),
                            child: Icon(Icons.audio_file_rounded, color: amberInk),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(trKey('ca.pickAudio'), style: text.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                                Text(trKey('ca.pickAudioSub'),
                                    style: text.copyWith(fontSize: 12.5, color: cs.onSurfaceVariant)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                  child: Text(trKey('ca.songNote'),
                      style: text.copyWith(fontSize: 12.5, height: 1.4, color: cs.onSurfaceVariant)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.song,
    required this.chosen,
    required this.playing,
    required this.scheme,
    required this.highlight,
    required this.onTap,
    required this.onSend,
  });

  final FoundSong song;
  final bool chosen;
  final bool playing;
  final ColorScheme scheme;
  final Color highlight;
  final VoidCallback onTap;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final cs = scheme;
    final sub = playing
        ? trKey('ca.songListening').replaceAll('{artist}', song.artist)
        : (song.fullMs > 0 ? '${song.artist} · ${_clock(song.fullMs)}' : song.artist);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(color: chosen ? highlight : Colors.transparent, borderRadius: BorderRadius.circular(20)),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const ColoredBox(color: Color(0xFF3A2528)),
                        if (song.cover.isNotEmpty)
                          StorageImage(
                            imageUrl: song.cover,
                            fit: BoxFit.cover,
                            memCacheWidth: 156,
                            placeholder: (_, _) => const SizedBox.shrink(),
                            errorWidget: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ColoredBox(color: song.cover.isEmpty ? Colors.transparent : const Color(0x40000000)),
                        Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: ProfileTheme.bodyFont,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface)),
                      Text(sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 12.5, color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: chosen
                      ? Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: FilledButton(
                            onPressed: onSend,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                            ),
                            child: Text(trKey('ca.send')),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
