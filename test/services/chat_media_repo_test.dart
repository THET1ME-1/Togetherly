import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/chat/chat_media_repo.dart';

/// «Медиа чата» (экран 9 макета): ответ сервера и раскладка по месяцам.
void main() {
  const raw = {
    'tabs': {
      'visual': {'n': 248, 'bytes': 1000},
      'file': {'n': 12, 'bytes': 200},
      'music': {'n': 9, 'bytes': 0},
      'voice': {'n': 431, 'bytes': 0},
      'places': {'n': 6, 'bytes': 0},
    },
    'bytes': 1200,
    'months': {
      'visual': [
        {'month': '2026-12', 'n': 23, 'bytes': 96},
        {'month': '2025-08', 'n': 2, 'bytes': 5},
      ],
      'file': [
        {'month': '2026-11', 'n': 12, 'bytes': 200},
      ],
    },
  };

  test('вкладки, всего и месяцы', () {
    final s = ChatMediaStats.fromJson(raw);
    expect(s.count(ChatMediaTab.visual), 248);
    expect(s.count(ChatMediaTab.voice), 431);
    expect(s.bytes, 1200);
    expect(s.month(ChatMediaTab.visual, '2026-12')?.n, 23);
    expect(s.month(ChatMediaTab.visual, '2026-12')?.bytes, 96);
    expect(s.firstMonth, '2025-08');
  });

  test('мусор — пустой счёт, не падение', () {
    final s = ChatMediaStats.fromJson('x');
    expect(s.count(ChatMediaTab.visual), 0);
    expect(s.firstMonth, isNull);
    expect(ChatMediaStats.fromJson(ChatMediaStats.fromJson(raw).toJson()).count(ChatMediaTab.file), 12);
  });

  test('месяц по местному времени: ключ и порядок', () {
    expect(monthKeyOf(DateTime(2026, 12, 31, 23, 59).millisecondsSinceEpoch), '2026-12');
    final groups = groupByMonth([
      (ts: DateTime(2026, 12, 2).millisecondsSinceEpoch, v: 'a'),
      (ts: DateTime(2026, 12, 1).millisecondsSinceEpoch, v: 'b'),
      (ts: DateTime(2026, 11, 30).millisecondsSinceEpoch, v: 'c'),
    ], (x) => x.ts);
    expect(groups.map((g) => g.month), ['2026-12', '2026-11']);
    expect(groups.first.items.map((x) => x.v), ['a', 'b']);
  });

  test('подпись месяца: этот год без года, прошлые — с годом', () {
    final now = DateTime(2026, 12, 12);
    expect(monthTitle('2026-12', now: now, names: const ['', 'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь', 'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь']), 'Декабрь');
    expect(monthTitle('2025-08', now: now, names: const ['', 'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь', 'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь']), 'Август 2025');
  });
}
