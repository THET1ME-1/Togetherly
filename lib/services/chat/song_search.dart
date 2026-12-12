import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../models/chat_attachment.dart';
import '../music_meta_service.dart';

/// Песня из поиска: отрывок на 30 с, обложка, ссылка целиком.
class FoundSong {
  const FoundSong({
    required this.title,
    required this.artist,
    required this.preview,
    this.cover = '',
    this.link = '',
    this.ms = 30000,
    this.fullMs = 0,
  });

  final String title;
  final String artist;
  final String preview;
  final String cover;
  final String link;

  /// Длина отрывка: оба сервиса отдают 30 с.
  final int ms;

  /// Длина песни целиком — «Сансара · 3:41» в списке; 0 — неизвестна.
  final int fullMs;

  FoundSong withLink(String l) =>
      FoundSong(title: title, artist: artist, preview: preview, cover: cover, link: l, ms: ms, fullMs: fullMs);

  ChatAttachment toAttachment() => ChatAttachment(
        kind: ChatAttachKind.song,
        title: title,
        artist: artist,
        preview: preview,
        cover: cover,
        link: link,
        ms: ms,
      );
}

String _s(dynamic v) => v is String ? v.trim() : '';

/// Ответ iTunes Search (`entity=song`). Обложку берём 300 точек вместо 100.
List<FoundSong> parseItunesSongs(dynamic body) {
  final results = body is Map ? body['results'] : null;
  if (results is! List) return const [];
  return [
    for (final r in results)
      if (r is Map && _s(r['previewUrl']).isNotEmpty && _s(r['trackName']).isNotEmpty)
        FoundSong(
          title: _s(r['trackName']),
          artist: _s(r['artistName']),
          preview: _s(r['previewUrl']),
          cover: _s(r['artworkUrl100']).replaceFirst('/100x100bb.', '/300x300bb.'),
          link: _s(r['trackViewUrl']),
          fullMs: r['trackTimeMillis'] is num ? (r['trackTimeMillis'] as num).toInt() : 0,
        ),
  ];
}

/// Ответ Deezer `/search`. Ссылка на отрывок у Deezer подписана и живёт часы,
/// поэтому главное в записи — ссылка на трек: по ней отрывок берётся заново.
List<FoundSong> parseDeezerSongs(dynamic body) {
  final data = body is Map ? body['data'] : null;
  if (data is! List) return const [];
  return [
    for (final r in data)
      if (r is Map && _s(r['preview']).isNotEmpty && _s(r['title']).isNotEmpty)
        FoundSong(
          title: _s(r['title']),
          artist: r['artist'] is Map ? _s((r['artist'] as Map)['name']) : '',
          preview: _s(r['preview']),
          cover: r['album'] is Map ? _s((r['album'] as Map)['cover_medium']) : '',
          link: _s(r['link']).isNotEmpty ? _s(r['link']) : 'https://www.deezer.com/track/${r['id']}',
          fullMs: r['duration'] is num ? (r['duration'] as num).toInt() * 1000 : 0,
        ),
  ];
}

String? deezerTrackId(String link) => RegExp(r'deezer\.com/(?:[a-z]{2}/)?track/(\d+)').firstMatch(link)?.group(1);

/// Отрывок, который надо взять заново перед включением (подписанный Deezer).
bool needsFreshPreview(FoundSong s) => s.preview.contains('dzcdn.net') && deezerTrackId(s.link) != null;

/// Вставили ссылку на песню из музыкального сервиса, а не слова поиска.
bool isSongLink(String q) {
  final u = Uri.tryParse(q.trim());
  if (u == null || !u.hasScheme || !u.scheme.startsWith('http')) return false;
  const hosts = ['spotify.com', 'spotify.link', 'music.yandex.', 'music.apple.com', 'itunes.apple.com', 'deezer.com', 'deezer.page.link'];
  return hosts.any(u.host.contains);
}

String _norm(String s) => s.toLowerCase().replaceAll('ё', 'е').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Одна и та же песня из двух сервисов или с двух альбомов — одной строкой.
List<FoundSong> dedupeSongs(List<FoundSong> list) {
  final seen = <String>{};
  return [
    for (final s in list)
      if (seen.add('${_norm(s.title)}|${_norm(s.artist)}')) s,
  ];
}

/// Поиск: сперва iTunes (отрывки не протухают), к нему Deezer — у него
/// шире русская и украинская музыка. Один упал — хватает второго.
class SongSearch {
  SongSearch({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  Future<List<FoundSong>> search(String query, {String country = 'us'}) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final enc = Uri.encodeQueryComponent(q);
    final results = await Future.wait([
      _get('https://itunes.apple.com/search?term=$enc&entity=song&limit=25&country=$country', parseItunesSongs),
      _get('https://api.deezer.com/search?q=$enc&limit=25', parseDeezerSongs),
    ]);
    // Вперемешку по одной: лучшие совпадения обоих сервисов наверху.
    final a = results[0], b = results[1];
    final mixed = <FoundSong>[
      for (var i = 0; i < a.length || i < b.length; i++) ...[
        if (i < a.length) a[i],
        if (i < b.length) b[i],
      ],
    ];
    return dedupeSongs(mixed);
  }

  /// Вставили ссылку: узнать песню (`MusicMetaService` — Spotify, Яндекс,
  /// Apple, Deezer), найти её отрывок поиском, а «Слушать полностью» вести
  /// по той самой ссылке, что вставили.
  Future<List<FoundSong>> byLink(String link, {String country = 'us'}) async {
    final meta = await MusicMetaService.instance.fetch(link.trim());
    final title = (meta['title'] ?? '').trim();
    final artist = (meta['artist'] ?? '').trim();
    if (title.isEmpty) return const [];
    final found = await search('$artist $title'.trim(), country: country);
    final cover = (meta['cover'] ?? '').trim();
    if (found.isEmpty) return const [];
    final best = found.first;
    return [
      FoundSong(
        title: title,
        artist: artist.isEmpty ? best.artist : artist,
        preview: best.preview,
        cover: cover.isNotEmpty ? cover : best.cover,
        link: link.trim(),
        fullMs: best.fullMs,
      ),
    ];
  }

  /// Свежий отрывок Deezer по ссылке на трек; null — оставить прежний.
  Future<String?> freshPreview(String link) async {
    final id = deezerTrackId(link);
    if (id == null) return null;
    try {
      final r = await _client.get(Uri.parse('https://api.deezer.com/track/$id')).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final p = _s((jsonDecode(utf8.decode(r.bodyBytes)) as Map)['preview']);
      return p.isEmpty ? null : p;
    } catch (e) {
      debugPrint('SongSearch.freshPreview: $e');
      return null;
    }
  }

  Future<List<FoundSong>> _get(String url, List<FoundSong> Function(dynamic) parse) async {
    try {
      final r = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return const [];
      return parse(jsonDecode(utf8.decode(r.bodyBytes)));
    } catch (e) {
      debugPrint('SongSearch: $url — $e');
      return const [];
    }
  }
}
