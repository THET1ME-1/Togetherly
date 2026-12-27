import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/map/country_names.dart';
import 'package:love_app/services/map/country_shapes.dart';

/// Страна по точке — офлайн, по границам Natural Earth 50m: «12 мест · 5
/// стран» считается на телефоне, точки пары никуда не уходят.
void main() {
  late CountryShapes shapes;
  setUpAll(() {
    final bytes = File('assets/map/countries.bin').readAsBytesSync();
    shapes = CountryShapes.parse(ByteData.sublistView(bytes));
  });

  test('города внутри стран', () {
    expect(shapes.countryOf(47.0105, 28.8638), 'MDA');
    expect(shapes.countryOf(48.8566, 2.3522), 'FRA');
    expect(shapes.countryOf(25.69, 32.64), 'EGY');
    expect(shapes.countryOf(52.52, 13.40), 'DEU');
  });

  test('у берега, где грубая граница ушла в море, — ближайшая страна', () {
    expect(shapes.countryOf(46.48, 30.72), 'UKR'); // Одесса
    expect(shapes.countryOf(35.24, 24.81), 'GRC'); // Крит
  });

  test('открытое море — ничья', () {
    expect(shapes.countryOf(35.0, 18.0), isNull);
    expect(shapes.countryOf(0, -30), isNull);
  });

  test('маленькие страны на месте, их не было в грубых контурах', () {
    expect(shapes.countryOf(35.90, 14.51), 'MLT');
    expect(shapes.countryOf(43.737, 7.424), 'MCO');
    expect(shapes.countryOf(1.35, 103.82), 'SGP');
  });

  test('Крым не записан ни за кем', () {
    expect(shapes.countryOf(45.3, 34.3), isNull);
    expect(shapes.byCode.containsKey('---'), isFalse);
    expect(shapes.countryOf(55.75, 37.62), 'RUS');
    expect(shapes.countryOf(50.45, 30.52), 'UKR');
  });

  test('сердечко встаёт внутрь страны, силуэт умещается в 100', () {
    for (final c in shapes.all) {
      expect(c.contains(c.pinLng, c.pinLat), isTrue, reason: c.code);
      final s = c.silhouette.size;
      expect(s.longestSide, closeTo(100, .01), reason: c.code);
      expect(s.shortestSide, greaterThan(3), reason: c.code);
    }
  });

  test('у каждой страны есть название на всех языках', () {
    final names = CountryNames.parse(File('assets/map/country_names.json').readAsStringSync());
    for (final code in shapes.byCode.keys) {
      for (final lang in ['ru', 'en', 'pt', 'it', 'es', 'fr', 'de', 'uk', 'zh']) {
        if (code != 'USA') expect(names.of(code, lang), isNot(code), reason: '$code $lang');
      }
    }
    expect(names.of('MDA', 'uk'), 'Молдова');
  });

  test('линия смены дат: Чукотка — Россия, а море на той же широте — ничьё', () {
    expect(shapes.countryOf(66.5, 178), 'RUS');
    expect(shapes.countryOf(66.2, -172), 'RUS');
    expect(shapes.countryOf(69.65, 18.96), 'NOR');
    expect(shapes.countryOf(68.5, -5), isNull);
    expect(shapes.countryOf(-17.8, 178), 'FJI');
  });
}
