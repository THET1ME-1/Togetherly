import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tools/tree_lift_table.dart';

/// Сервер поднимает игрушки из-за коробок по таблице `tree_lift.js`. Поменялась
/// ёлка или коробки — таблица обязана быть пересобрана, иначе сервер поднимет
/// мимо коробки или пропустит застрявшую.
void main() {
  test('таблица подъёма на сервере совпадает с геометрией ёлки и коробок', () {
    final table = buildTreeLiftTable();
    expect(table['fir'], isNotEmpty);
    expect(File(kTreeLiftJs).readAsStringSync(), treeLiftJs(table),
        reason: 'пересобери: flutter test test/tools/tree_lift_table.dart');
  });
}
