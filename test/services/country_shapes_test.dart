import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/map/country_shapes.dart';

/// Страна по точке — офлайн, по границам Natural Earth 110m: «12 мест · 5
/// стран» считается на телефоне, точки пары никуда не уходят.
void main() {
  late CountryShapes shapes;
  setUpAll(() {
    final bytes = File('assets/map/countries_110m.bin').readAsBytesSync();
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
}
