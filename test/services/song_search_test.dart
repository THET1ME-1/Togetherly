import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/services/chat/song_search.dart';

/// Поиск песни для скрепки (экран 6 макета, 12.12.2026). Ответы сняты с
/// настоящих iTunes Search и Deezer.
void main() {
  dynamic fixture(String name) => jsonDecode(File('test/fixtures/$name').readAsStringSync());

  test('iTunes: название, исполнитель, отрывок, обложка крупнее, ссылка', () {
    final list = parseItunesSongs(fixture('itunes_search.json'));
    expect(list.length, 3);
    final s = list.first;
    expect((s.title, s.artist), ('Звёзды', 'Uma2rman'));
    expect(s.preview, startsWith('https://audio-ssl.itunes.apple.com/'));
    expect(s.cover, contains('/300x300bb.jpg'));
    expect(s.link, startsWith('https://music.apple.com/'));
    expect(s.ms, 30000);
    expect(s.fullMs, 330557);
    expect(parseDeezerSongs(fixture('deezer_search.json')).first.fullMs, 227000);
  });

  test('ссылка на песню узнаётся, остальное — поиск', () {
    expect(isSongLink('https://open.spotify.com/track/abc'), isTrue);
    expect(isSongLink('https://music.yandex.ru/album/1/track/2'), isTrue);
    expect(isSongLink('https://music.apple.com/ru/album/x/1?i=2'), isTrue);
    expect(isSongLink('https://www.deezer.com/track/4459739512'), isTrue);
    expect(isSongLink('сансара'), isFalse);
    expect(isSongLink('https://example.com/song'), isFalse);
  });

  test('Deezer: в ссылке — трек, отрывок обновляется по нему', () {
    final list = parseDeezerSongs(fixture('deezer_search.json'));
    expect(list.length, 3);
    final s = list.first;
    expect((s.title, s.artist), ('Звезды', 'Игорь Буторин'));
    expect(s.link, 'https://www.deezer.com/track/4459739512');
    expect(s.cover, contains('dzcdn.net'));
    expect(deezerTrackId(s.link), '4459739512');
    expect(needsFreshPreview(s), isTrue);
    expect(needsFreshPreview(parseItunesSongs(fixture('itunes_search.json')).first), isFalse);
  });

  test('без отрывка песня не берётся: играть было бы нечего', () {
    expect(parseItunesSongs({'results': [{'trackName': 'А', 'artistName': 'Б'}]}), isEmpty);
    expect(parseDeezerSongs({'data': [{'title': 'А', 'artist': {'name': 'Б'}, 'preview': ''}]}), isEmpty);
    expect(parseItunesSongs('мусор'), isEmpty);
    expect(parseDeezerSongs(null), isEmpty);
  });

  test('найденное — вложение-песня', () {
    final a = parseItunesSongs(fixture('itunes_search.json')).first.toAttachment();
    expect(a.kind, ChatAttachKind.song);
    expect((a.title, a.artist, a.ms), ('Звёзды', 'Uma2rman', 30000));
    expect(a.preview, isNotEmpty);
  });

  test('повторы одной песни разных альбомов склеиваются', () {
    final s = parseItunesSongs(fixture('itunes_search.json')).first;
    expect(dedupeSongs([s, s, ...parseDeezerSongs(fixture('deezer_search.json'))]).length, 4);
  });
}
