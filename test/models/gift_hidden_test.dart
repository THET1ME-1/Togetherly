import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/partner_profile.dart';

/// Подарки, убранные с полки (11.12.2026, письмо Nesso: «в профиле подарок
/// от бывшего партнёра, не желаю его видеть»).
///
/// Запись остаётся на сервере с `hidden = true`. Полка, счётчик и записки её
/// не показывают, а список «Скрытые» показывает, чтобы подарок можно было
/// вернуть.
void main() {
  Map<String, dynamic> rec(
    String id, {
    String key = 'heart',
    String sender = 'ex',
    String created = '2026-07-14 10:00:00.000Z',
    Object? hidden,
  }) =>
      {
        'id': id,
        'gift_key': key,
        'sender_uid': sender,
        'created': created,
        'state': 'reacted',
        'hidden': ?hidden,
      };

  final records = [
    rec('a', key: 'heart', created: '2026-07-14 10:00:00.000Z'),
    rec('b', key: 'heart', hidden: true, created: '2026-07-15 10:00:00.000Z'),
    rec('c', key: 'star', sender: 'now', created: '2026-07-16 10:00:00.000Z'),
    rec('d', key: 'star', hidden: 'true', created: '2026-07-17 10:00:00.000Z'),
    rec('e', key: 'cake', hidden: false),
  ];

  test('Запись помнит свой номер и отметку', () {
    final memo = memosOfKey([rec('a')], 'heart').single;
    expect(memo.id, 'a');
    expect(memo.hidden, isFalse);
  });

  test('Полка и записки без скрытых', () {
    final shown = shownGiftRecords(records);
    expect(shown.map((r) => r['id']), ['a', 'c', 'e']);
    final shelf = tallyGifts(shown);
    expect({for (final t in shelf) t.key: t.count},
        {'heart': 1, 'star': 1, 'cake': 1});
  });

  test('Скрытые — отдельным списком, свежие сверху', () {
    final hidden = hiddenGiftMemos(records);
    expect(hidden.map((m) => m.id), ['d', 'b']);
    expect(hidden.every((m) => m.hidden), isTrue);
  });

  test('Все видимые подарки одного дарителя', () {
    expect(shownGiftIdsFrom(records, 'ex'), ['a', 'e']);
    expect(shownGiftIdsFrom(records, 'now'), ['c']);
    expect(shownGiftIdsFrom(records, ''), isEmpty);
  });

  test('Дубли уходят сначала без слов, потом самые старые', () {
    final memos = [
      GiftMemo(id: 'new_note', giftKey: 'hug', sentAt: DateTime(2026, 5, 1), note: 'Люблю'),
      GiftMemo(id: 'new_bare', giftKey: 'hug', sentAt: DateTime(2026, 4, 1)),
      GiftMemo(id: 'old_note', giftKey: 'hug', sentAt: DateTime(2025, 1, 1), note: 'Привет'),
      GiftMemo(id: 'old_bare', giftKey: 'hug', sentAt: DateTime(2025, 2, 1)),
      const GiftMemo(id: 'no_date', giftKey: 'hug'),
    ];
    expect(giftsToHide(memos, 2), ['no_date', 'old_bare']);
    expect(giftsToHide(memos, 4), ['no_date', 'old_bare', 'new_bare', 'old_note']);
    expect(giftsToHide(memos, 99).length, 5);
    expect(giftsToHide(memos, 0), isEmpty);
  });

  test('Убрать из списка по номерам, не трогая остальное', () {
    final after = withHiddenFlag(records, {'a', 'c'}, hidden: true);
    expect(shownGiftRecords(after).map((r) => r['id']), ['e']);
    final back = withHiddenFlag(after, {'b'}, hidden: false);
    expect(shownGiftRecords(back).map((r) => r['id']), ['b', 'e']);
    // Исходный список не меняется: полка перерисуется по новому.
    expect(shownGiftRecords(records).map((r) => r['id']), ['a', 'c', 'e']);
  });
}
