import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/pair_countries.dart';

void main() {
  const been = CountryMark(been: 1), want = CountryMark(want: true);

  test('чья страна: вместе важнее, чем порознь, порознь — чем один', () {
    const p = PairCountries(
      mine: {'DEU': been, 'UKR': been, 'ROU': been, 'ITA': want, 'ISL': want},
      partner: {'POL': been, 'UKR': been, 'ITA': want},
      together: {'ROU': CountryTogether()},
    );
    expect(p.kindOf('DEU'), CountryKind.me);
    expect(p.kindOf('POL'), CountryKind.partner);
    expect(p.kindOf('UKR'), CountryKind.apart);
    expect(p.kindOf('ROU'), CountryKind.together);
    expect(p.kindOf('ITA'), CountryKind.wantBoth);
    expect(p.kindOf('ISL'), CountryKind.want);
    expect(p.kindOf('FRA'), CountryKind.none);
    // «Оба порознь» — в счёт каждому, но не в «Вместе»
    expect([for (final f in CountryFilter.values) p.count(f)], [1, 3, 3]);
    expect(p.wants, ['ITA', 'ISL']);
  });

  test('воспоминание само закрашивает страну автора', () {
    const p = PairCountries(memoryMine: {'ROU'}, memoryPartner: {'TUR'});
    expect(p.kindOf('ROU'), CountryKind.me);
    expect(p.kindOf('TUR'), CountryKind.partner);
    // Из одной страны воспоминания у обоих — были оба, вместе ли — неизвестно
    expect(const PairCountries(memoryMine: {'ROU'}, memoryPartner: {'ROU'}).kindOf('ROU'), CountryKind.apart);
  });

  test('снятая страна не закрашивается воспоминанием снова', () {
    final p = const PairCountries(memoryMine: {'ROU'}).markBeen('ROU', false);
    expect(p.kindOf('ROU'), CountryKind.none);
    expect(p.ask, isNull);
  });

  test('«Были там вместе?» — раз на страну, сперва где были оба', () {
    const p = PairCountries(memoryMine: {'AUT', 'ROU'}, memoryPartner: {'ROU'});
    expect(p.ask, 'ROU');
    expect(p.copyWith(apart: {'ROU'}).ask, 'AUT');
    expect(p.copyWith(apart: {'ROU', 'AUT'}).ask, isNull);
    expect(p.copyWith(apart: {'ROU'}).kindOf('ROU'), CountryKind.apart);
    expect(p.markTogether('ROU', true).ask, 'AUT');
  });

  test('мечта сбывается, только если хотели оба', () {
    const both = PairCountries(mine: {'ITA': want}, partner: {'ITA': want});
    expect(both.markTogether('ITA', true).together['ITA']!.dream, isTrue);
    expect(const PairCountries(mine: {'ITA': want}).markTogether('ITA', true).together['ITA']!.dream, isFalse);
    // Поправили год — праздник не повторяется и не пропадает
    final y = both.markTogether('ITA', true, year: 2026, by: 'a', at: 5).markTogether('ITA', true, year: 2025, by: 'b', at: 9);
    expect((y.together['ITA']!.year, y.together['ITA']!.by, y.together['ITA']!.at, y.together['ITA']!.dream), (2025, 'a', 5, true));
  });

  test('«был» гасит «хочу»; «вместе» сняли — остаётся своё', () {
    final p = const PairCountries(mine: {'ITA': want}).markBeen('ITA', true, year: 2024);
    expect(p.mine['ITA']!.want, isFalse);
    expect(p.yearOf('ITA'), 2024);
    expect(p.markTogether('ITA', true).markTogether('ITA', false).kindOf('ITA'), CountryKind.me);
  });

  test('ответ сервера, кэш и событие партнёра', () {
    final j = {
      'people': {
        'a': {'DEU': {'been': 1, 'year': 2023, 'want': false}},
        'b': {'ITA': {'been': 0, 'year': null, 'want': true}},
      },
      'together': {'ROU': {'year': 2024, 'by': 'b', 'dream': true, 'at': 7}},
    };
    final p = PairCountries.fromServer(j, me: 'a', partnerUid: 'b');
    expect(p.toServer(me: 'a', partnerUid: 'b'), j);
    expect(p.applyRecord({'code': 'FRA', 'by': 'b', 'what': 'been', 'been': 1, 'want': false}, me: 'a').kindOf('FRA'), CountryKind.partner);
    expect(p.applyRecord({'code': 'FRA', 'by': 'a', 'what': 'want', 'been': 0, 'want': true}, me: 'a').kindOf('FRA'), CountryKind.want);
    expect(p.applyRecord({'code': 'ROU', 'by': 'b', 'what': 'together', 'on': false}, me: 'a').kindOf('ROU'), CountryKind.none);
    expect(PairCountries.fromServer(const {}, me: 'a', partnerUid: '').kinds, isEmpty);
  });
}
