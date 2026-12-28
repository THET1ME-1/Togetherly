import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/tu_wear.dart';

TuWear _w(String key, String cat, {String src = 'coins', bool retired = false, int sort = 500}) => TuWear(
  key: key,
  cat: cat,
  src: src,
  nameRu: key,
  nameEn: key,
  iconKey: '',
  layers: const {},
  price: 100,
  sort: sort,
  retired: retired,
);

/// Вкладка «Мои вещи» (28.12.2026, просьба людей): всё своё в одном месте,
/// а не по одному разделу за раз.
void main() {
  final hoodie = _w('hoodie', 'outfit', sort: 1);
  final suit = _w('suit', 'outfit', src: 'chest', sort: 2);
  final specs = _w('specs', 'glasses');
  final hat = _w('hat', 'top', retired: true);
  final bee = _w('bee', 'pet');
  final all = [bee, hat, specs, suit, hoodie];

  test('свои вещи лежат по разделам в порядке вкладок, пустых разделов нет', () {
    final shelves = myWardrobe(all, owned: {'bee', 'hoodie', 'suit'});
    expect([for (final s in shelves) s.cat], ['outfit', 'pet']);
    expect([for (final w in shelves.first.items) w.key], ['hoodie', 'suit']);
  });

  test('снятая с продажи вещь остаётся у хозяина, чужая не видна', () {
    expect([for (final s in myWardrobe(all, owned: {'hat'})) s.cat], ['top']);
    expect(myWardrobe(all, owned: const {}), isEmpty);
  });
}
