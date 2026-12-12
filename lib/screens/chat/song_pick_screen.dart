import 'dart:async';

import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../services/chat/song_search.dart';
import '../../services/voice_player_service.dart';
import '../../theme/profile_theme.dart';
import '../../widgets/chat/chat_haptics.dart';
import '../../widgets/storage_image.dart';

typedef SongSearchFn = Future<List<FoundSong>> Function(String query);

/// Выбор песни — экран 6 макета: поиск по iTunes и Deezer, отрывок по
/// касанию обложки, выбор — касанием строки.
Future<FoundSong?> openSongPick(BuildContext context, {SongSearchFn? search, ColorScheme? scheme}) {
  return Navigator.of(context).push<FoundSong>(PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => SongPickScreen(search: search, scheme: scheme),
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
  const SongPickScreen({super.key, this.search, this.scheme});
  final SongSearchFn? search;
  final ColorScheme? scheme;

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
  String _previewing = '';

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
    final res = await (widget.search ?? (q) => _searcher.search(q, country: country))(q.trim());
    if (!mounted || my != _asked) return;
    setState(() {
      _found = res;
      _loading = false;
    });
  }

  Future<void> _preview(FoundSong s) async {
    ChatHaptics.tap();
    final player = VoicePlayerService.instance;
    if (_previewing == s.preview && player.isCurrent(_previewId)) {
      await player.toggle(messageId: _previewId, url: s.preview);
      return;
    }
    setState(() => _previewing = s.preview);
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

    Widget message(String key) => Padding(
          padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
          child: Text(
            trKey(key),
            textAlign: TextAlign.center,
            style: text.copyWith(fontSize: 15, color: cs.onSurfaceVariant, height: 1.4),
          ),
        );

    return Theme(
      data: Theme.of(context).copyWith(colorScheme: cs),
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: trKey('ca.close'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back_rounded, color: cs.onSurface),
                    ),
                    Expanded(
                      child: Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _query,
                                autofocus: true,
                                onChanged: _onChanged,
                                textInputAction: TextInputAction.search,
                                onSubmitted: _run,
                                cursorColor: cs.primary,
                                style: text.copyWith(fontSize: 16),
                                decoration: InputDecoration(
                                  isDense: true,
                                  border: InputBorder.none,
                                  hintText: trKey('ca.songHint'),
                                  hintStyle: text.copyWith(fontSize: 16, color: cs.onSurfaceVariant),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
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
                              padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
                              itemCount: found.length,
                              itemBuilder: (context, i) {
                                final s = found[i];
                                final p = VoicePlayerService.instance;
                                final playing = _previewing == s.preview &&
                                    p.isCurrent(_previewId) &&
                                    (p.state.playing || p.state.loading);
                                return _SongRow(
                                  song: s,
                                  playing: playing,
                                  scheme: cs,
                                  onPreview: () => _preview(s),
                                  onPick: () {
                                    ChatHaptics.send();
                                    Navigator.of(context).pop(s);
                                  },
                                );
                              },
                            ),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.song,
    required this.playing,
    required this.scheme,
    required this.onPreview,
    required this.onPick,
  });

  final FoundSong song;
  final bool playing;
  final ColorScheme scheme;
  final VoidCallback onPreview;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final cs = scheme;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onPick,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            Semantics(
              button: true,
              label: trKey(playing ? 'ca.pause' : 'ca.play'),
              child: GestureDetector(
                onTap: onPreview,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: cs.primaryContainer),
                        if (song.cover.isNotEmpty)
                          StorageImage(
                            imageUrl: song.cover,
                            fit: BoxFit.cover,
                            memCacheWidth: 156,
                            placeholder: (_, _) => const SizedBox.shrink(),
                            errorWidget: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ColoredBox(color: playing ? const Color(0x59000000) : const Color(0x26000000)),
                        Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: ProfileTheme.bodyFont,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 13, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_upward_rounded, size: 20, color: cs.primary),
          ],
        ),
      ),
    );
  }
}
