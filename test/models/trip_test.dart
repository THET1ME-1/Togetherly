import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/trip.dart';

DateTime d(int y, int m, int day) => DateTime(y, m, day, 15, 30);
TripMemo m(String id, DateTime at, {String? code = 'ROU', String author = 'me'}) =>
    TripMemo(id: id, at: at, author: author, code: code);
Trip t(String id, DateTime? a, DateTime? b, {String code = 'ROU', String who = kTripBoth, TripExact exact = TripExact.day, int at = 0}) =>
    Trip.dated(id: id, code: code, who: who, exact: exact, start: a, end: b, at: at);
TripBook book(List<Trip> list, [Map<String, String> put = const {}]) => TripBook(trips: {for (final x in list) x.id: x}, put: put);

void main() {
  test('дни считаются включительно, перевод часов не мешает', () {
    expect(t('a', d(2025, 12, 28), d(2026, 1, 2)).days, 6);
    expect(t('a', d(2024, 3, 30), d(2024, 4, 1)).days, 3);
    expect(t('a', d(2024, 5, 3), null).days, 1);
  });

  test('месяц и год — от края до края', () {
    final feb = t('a', d(2024, 2, 17), null, exact: TripExact.month);
    expect((feb.start, feb.end), (DateTime.utc(2024, 2, 1), DateTime.utc(2024, 2, 29)));
    final y = t('a', d(2019, 6, 1), null, exact: TripExact.year);
    expect((y.start, y.end, y.days), (DateTime.utc(2019), DateTime.utc(2019, 12, 31), 0));
  });

  test('номер посещения — по датам, старая поездка сдвигает остальные', () {
    final a = t('a', d(2024, 5, 3), d(2024, 5, 9)), b = t('b', d(2025, 12, 28), d(2026, 1, 2));
    final old = t('c', d(2019, 1, 1), null, exact: TripExact.year), lost = t('d', null, null, exact: TripExact.none);
    expect(book([b, a]).numberOf(b), 2);
    final all = book([b, a, old, lost]);
    expect([for (final x in [old, a, b, lost]) all.numberOf(x)], [1, 2, 3, 0]);
    expect([for (final x in all.inCountry('ROU')) x.id], ['d', 'c', 'a', 'b']);
  });

  test('воспоминания ложатся по стране и датам, края входят', () {
    final b = book([t('a', d(2024, 5, 3), d(2024, 5, 9))]);
    final got = b.spread([
      m('first', d(2024, 5, 3)),
      m('last', DateTime(2024, 5, 9, 23, 59)),
      m('before', d(2024, 5, 2)),
      m('after', d(2024, 5, 10)),
      m('other', d(2024, 5, 5), code: 'BGR'),
      m('noplace', d(2024, 5, 5), code: null),
    ]);
    expect(got, {'first': 'a', 'last': 'a', 'noplace': 'a'});
  });

  test('без места в «месяц» и «год» не кладём', () {
    final b = book([t('a', d(2024, 5, 1), null, exact: TripExact.month)]);
    expect(b.spread([m('x', d(2024, 5, 5), code: null), m('y', d(2024, 5, 5))]), {'y': 'a'});
  });

  test('поездка одного — только его записи', () {
    final b = book([t('a', d(2024, 5, 3), d(2024, 5, 9), who: 'me')]);
    expect(b.spread([m('mine', d(2024, 5, 4)), m('hers', d(2024, 5, 4), author: 'p')]), {'mine': 'a'});
  });

  test('подходят две — берём короче', () {
    final b = book([t('year', d(2024, 1, 1), null, exact: TripExact.year), t('week', d(2024, 5, 3), d(2024, 5, 9))]);
    expect(b.spread([m('x', d(2024, 5, 4)), m('y', d(2024, 8, 4))]), {'x': 'week', 'y': 'year'});
  });

  test('переложенное руками сильнее дат; удалили поездку — снова по датам', () {
    final b = book([t('a', d(2024, 5, 3), d(2024, 5, 9)), t('b', d(2020, 1, 1), d(2020, 1, 3))], {'x': 'b', 'y': ''});
    final memos = [m('x', d(2024, 5, 4)), m('y', d(2024, 5, 4))];
    expect(b.spread(memos), {'x': 'b'});
    expect(b.without('b').spread(memos), {'x': 'a'});
    expect(b.withPut(['y'], null).spread(memos), {'x': 'b', 'y': 'a'});
  });

  test('подсказка: подряд, без перерыва больше трёх дней', () {
    final got = TripBook.empty.guesses([
      m('1', d(2026, 12, 19)), m('2', d(2026, 12, 20), author: 'p'), m('3', d(2026, 12, 23)),
      m('4', d(2026, 11, 1)),
      m('5', d(2026, 12, 20), code: null),
    ], homes: const {});
    expect([for (final g in got) (g.ids.join(), g.start.day, g.end.day)], [('123', 19, 23), ('4', 1, 1)]);
    expect(got.first.authors, {'me', 'p'});
    expect(got.first.key, 'ROU:1');
  });

  test('дома поездок не предлагаем, а то, что убрали руками, не возвращаем', () {
    final home = [for (var i = 1; i <= 6; i++) m('h$i', d(2026, i, 5), code: 'MDA')];
    final trip = [m('r', d(2026, 7, 1))];
    final homes = homeCountries([...home, ...trip]);
    expect(homes, {'MDA'});
    expect([for (final g in TripBook.empty.guesses([...home, ...trip], homes: homes)) g.code], ['ROU']);
    expect(book([], {'r': ''}).guesses(trip, homes: const {}), isEmpty);
  });

  test('страна, куда ездят раз в год, — не дом', () {
    expect(homeCountries([for (var y = 2019; y < 2027; y++) m('$y', d(y, 8, 1))]), isEmpty);
  });

  test('дни в стране: пересёкшиеся поездки не считаются дважды', () {
    expect(book([t('a', d(2024, 5, 3), d(2024, 5, 9)), t('b', d(2024, 5, 8), d(2024, 5, 10))]).daysIn('ROU'), 8);
  });

  test('туда и обратно через сервер', () {
    final b = book([Trip.dated(id: 'a', code: 'ROU', exact: TripExact.day, start: d(2024, 5, 3), end: d(2024, 5, 9), title: 'Сибиу', at: 5)], {'x': 'a'});
    final back = TripBook.fromServer(b.toServer());
    expect(back.toServer(), b.toServer());
    expect(Trip.fromJson({'id': 5}), isNull);
    expect(newTripId(), matches(RegExp(r'^[a-z0-9]{15}$')));
  });
}
