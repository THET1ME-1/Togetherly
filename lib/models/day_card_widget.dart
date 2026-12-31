import 'dart:math' as math;
import 'dart:ui';

/// Виджет «Карта дня» (27.12.2026): карта гадания, одна на двоих.
///
/// Какая сегодня карта, решает страница гадания; виджет держит то, что она
/// показала, и сам закрывает карту в полночь. Рубашка и стол — выбранные парой.
/// Раскладка здесь общая для превью (`DayCardView`), Android
/// (`DayCardPainter.kt`) и iPhone (`DayCardWidget.swift`): правишь — правь все три.
const String kDayCardAssets = 'https://togetherly.day/fortune/widget';

/// Сукно стола: основной цвет, светлое и тёмное пятно, строчка, вид уголков.
class DayCardTable {
  const DayCardTable(this.cloth, this.light, this.dark, this.stitch, {this.snow = false});

  final Color cloth, light, dark, stitch;
  final bool snow;

  /// Одной строкой для натива: `#2b5a6e,#35697e,#22495a,#efc267,star`.
  String get keys => '${_hex(cloth)},${_hex(light)},${_hex(dark)},${_hex(stitch)},${snow ? 'snow' : 'star'}';

  static String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  static DayCardTable? parse(Object? raw) {
    if (raw is! List || raw.length < 5) return null;
    final c = <Color>[];
    for (final v in raw.take(4)) {
      final n = int.tryParse('$v'.replaceFirst('#', ''), radix: 16);
      if (n == null || '$v'.length != 7) return null;
      c.add(Color(0xFF000000 | n));
    }
    return DayCardTable(c[0], c[1], c[2], c[3], snow: raw[4] == 'snow');
  }
}

/// Столы, рубашки и что стоит, пока пара ничего не выбирала. Свежий список —
/// `index.json` на сервере: новый стол доезжает без сборки.
class DayCardAssets {
  const DayCardAssets({required this.tables, required this.backs, required this.table, required this.back});

  final Map<String, DayCardTable> tables;
  final Set<String> backs;
  final String table, back;

  static const builtin = DayCardAssets(
    tables: {
      'plain': DayCardTable(Color(0xFF2B5A6E), Color(0xFF35697E), Color(0xFF22495A), Color(0xFFEFC267)),
      'ny': DayCardTable(Color(0xFFA52F3F), Color(0xFFB8404C), Color(0xFF84222F), Color(0xFFEFC267), snow: true),
    },
    backs: {'b_sky', 'b_roses', 'b_ny', 'b_koi', 'b_moth', 'b_keys', 'b_comet'},
    table: 'ny',
    back: 'b_ny',
  );

  static DayCardAssets? parse(Object? raw) {
    if (raw is! Map || raw['tables'] is! Map || raw['backs'] is! List) return null;
    final tables = <String, DayCardTable>{};
    (raw['tables'] as Map).forEach((k, v) {
      final t = DayCardTable.parse(v);
      if (t != null) tables['$k'] = t;
    });
    final backs = {for (final b in raw['backs'] as List) '$b'};
    if (!tables.containsKey(raw['table']) || !backs.contains(raw['back'])) return null;
    return DayCardAssets(tables: tables, backs: backs, table: '${raw['table']}', back: '${raw['back']}');
  }

  /// Стол пары. Пусто — пара не выбирала, тогда общий.
  DayCardTable tableOf(Object? v) => tables['${v ?? ''}'] ?? tables[table]!;

  /// Рубашка пары: страница хранит её именем файла, `b_koi.webp`.
  String backOf(Object? v) {
    final name = '${v ?? ''}'.replaceFirst('.webp', '');
    return backs.contains(name) ? name : back;
  }
}

/// Открытая карта: что показала страница.
class DayCard {
  const DayCard({required this.day, required this.card, required this.line, required this.deed});

  final String day, card, line, deed;

  static final _id = RegExp(r'^[a-z0-9]{2,24}$');
  static final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Из запроса страницы `day_open`. Чужое и битое — null.
  static DayCard? fromPage(Map<String, dynamic> op) {
    final day = '${op['day'] ?? ''}', card = '${op['card'] ?? ''}';
    if (op['op'] != 'day_open' || !_day.hasMatch(day) || !_id.hasMatch(card)) return null;
    String cut(Object? v, int n) {
      final s = '${v ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
      return s.length <= n ? s : s.substring(0, n);
    }

    return DayCard(day: day, card: card, line: cut(op['line'], 90), deed: cut(op['deed'], 140));
  }

  bool isToday(DateTime now) => day == dayKey(now);

  static String dayKey(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
}

/// Ключи виджета. Натив читает их же: `dayCardKeyNames` сверяет тест.
Map<String, String> dayCardLookKeys(String group, {required DayCardTable table, required String backPath}) => {
      'daycard_${group}_table': table.keys,
      'daycard_${group}_back': backPath,
    };

/// Чью карту показывает виджет: пары, выбранной в приложении. Нажатие ведёт в
/// гадание этой же пары, поэтому к другой виджет привязывать нельзя.
const String kDayCardGroupKey = 'daycard_latest_group';

Map<String, String> dayCardOpenKeys(String group, DayCard card, {required String cardPath}) => {
      'daycard_${group}_day': card.day,
      'daycard_${group}_card': cardPath,
      'daycard_${group}_line': card.line,
      'daycard_${group}_deed': card.deed,
    };

/// Раскладка: где лежит карта и текст. Единица [s] — 1/158 высоты макета.
class DayCardSpec {
  DayCardSpec(this.size)
      : wide = size.width / size.height > 1.45,
        s = size.width / size.height > 1.45
            ? math.min(size.height / 158, size.width / 280)
            : math.min(size.width, size.height) / 158;

  final Size size;
  final bool wide;
  final double s;

  static const double ratio = 160 / 114;

  Rect card({required bool open}) {
    final w = (wide ? 93 : (open ? 92 : 86)) * s, h = w * ratio;
    final left = wide ? 24 * s : (size.width - w) / 2 - (open ? 0 : 2 * s);
    return Rect.fromLTWH(left, (size.height - h) / 2 - (wide || open ? 0 : 5 * s), w, h);
  }

  double tilt({required bool open}) => wide ? -3 : (open ? 0 : -2);

  /// Ту выглядывает из-за закрытой карты.
  Rect get tu => wide
      ? Rect.fromLTWH(92 * s, size.height - (size.height - 158 * s) / 2 - 58 * s, 54 * s, 54 * s)
      : Rect.fromLTWH(size.width / 2 + 3 * s, size.height - (size.height - 158 * s) / 2 - 70 * s, 62 * s, 62 * s);

  Rect text({required bool open}) =>
      Rect.fromLTRB((open ? 134 : 158) * s, 18 * s, size.width - 24 * s, size.height - 18 * s);
}
