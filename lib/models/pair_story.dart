import 'dart:ui' show Color;

/// История пары (31.12.2026): «Ваш 2026», итоги следующих лет и всё, что
/// сервер пришлёт в том же окне. Приложение не знает ни дизайна, ни слов, ни
/// того, сколько в ней экранов: страница своя на каждый год, поэтому новая
/// выходит без обновления.
class PairStory {
  const PairStory({
    required this.id,
    required this.page,
    required this.now,
    required this.seen,
    required this.card,
  });

  final String id;

  /// Версия страницы: папка `togetherly.day/stories/<page>/`.
  final String page;

  /// Идёт сейчас — зовём с главной. Прошлые лежат в профиле.
  final bool now;

  /// Человек досмотрел её до конца.
  final bool seen;
  final PairStoryCard card;

  static final _id = RegExp(r'^[a-z0-9_]{1,32}$');
  static final _page = RegExp(r'^v[a-z0-9]{6,40}$');

  /// Запись из ответа сервера или `null`: одна битая не прячет остальные.
  static PairStory? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = '${raw['id']}', page = '${raw['page']}';
    if (!_id.hasMatch(id) || !_page.hasMatch(page)) return null;
    return PairStory(
      id: id,
      page: page,
      now: raw['when'] == 'now',
      seen: raw['seen'] == true,
      card: PairStoryCard.fromMap(raw['card']),
    );
  }

  static List<PairStory> listOf(Object? answer) {
    final items = answer is Map ? answer['items'] : null;
    return [
      if (items is List)
        for (final raw in items)
          if (fromMap(raw) case final PairStory story) story,
    ];
  }
}

/// Плитка входа: слова на всех языках, цвета и узор присылает сервер.
class PairStoryCard {
  const PairStoryCard({
    this.title = const {},
    this.text = const {},
    this.button = const {},
    this.pattern,
    this.background = const Color(0xFFFF5A3C),
    this.foreground = const Color(0xFFFFE9D6),
  });

  final Map<String, String> title;
  final Map<String, String> text;
  final Map<String, String> button;
  final String? pattern;
  final Color background;
  final Color foreground;

  static PairStoryCard fromMap(Object? raw) {
    if (raw is! Map) return const PairStoryCard();
    const plain = PairStoryCard();
    final pattern = '${raw['pattern'] ?? ''}';
    return PairStoryCard(
      title: _words(raw['title']),
      text: _words(raw['text']),
      button: _words(raw['button']),
      pattern: pattern.startsWith('https://togetherly.day/') ? pattern : null,
      background: _color(raw['bg']) ?? plain.background,
      foreground: _color(raw['fg']) ?? plain.foreground,
    );
  }

  /// Слово на языке человека; нет его — английское, нет и его — любое.
  static String pick(Map<String, String> words, String lang) =>
      words[lang] ?? words['en'] ?? (words.isEmpty ? '' : words.values.first);

  static Map<String, String> _words(Object? raw) => {
        if (raw is Map)
          for (final e in raw.entries)
            if (e.value is String && (e.value as String).trim().isNotEmpty) '${e.key}': (e.value as String).trim(),
      };

  static Color? _color(Object? raw) {
    final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch('$raw');
    return m == null ? null : Color(0xFF000000 | int.parse(m[1]!, radix: 16));
  }
}
