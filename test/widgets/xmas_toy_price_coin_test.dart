import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Цена игрушки в листе «Игрушки» — монетой Ту (`CoinImage`), как в
/// гардеробе и магазинах, а не системным значком (01.12.2026, владелец:
/// «почему вместо TY coin тут заглушка иконка»).
void main() {
  test('в листе игрушек цена — монетой Ту', () {
    final src = File('lib/widgets/xmas/toy_sheets.dart').readAsStringSync();
    expect(src.contains('Icons.toll'), isFalse);
    expect(src.contains('CoinImage('), isTrue);
  });
}
