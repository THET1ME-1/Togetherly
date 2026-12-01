import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/xmas_tree_geometry.dart';
import 'package:love_app/widgets/xmas/toy_boxes.dart';

/// Таблица подъёма игрушек из-за коробок для сервера (01.12.2026).
///
/// Сборки до запрета (`xtUnderBox` в `_canHang`) вешают игрушку на нижнюю
/// ветку прямо за коробкой, и её не достать: нажатие открывает коробку.
/// Сервер (`pb_hooks/tree.pb.js`, маршруты hang и move) по этой таблице
/// поднимает такую точку вверх по той же вертикали до первого места на хвое
/// вне коробки. Клетка 0,5 × 0,5 в единицах ёлки, ключ — x·2, пара — [y·2, новое y·2].
///
/// Пересобрать: `flutter test test/tools/tree_lift_table.dart` — пишет
/// `pocketbase/pb_hooks/tree_lift.js`. Совпадение с геометрией сторожит
/// `test/models/tree_lift_table_test.dart`.
const String kTreeLiftJs = 'pocketbase/pb_hooks/tree_lift.js';

Offset? _center(String kind, double x, double y) {
  final a = xtAnchor(kind, x, y);
  if (a == null) return null;
  final h = xtHangPoint(kind, a, yaw: kXtYaw);
  return h.screen + Offset(0, 7 * h.scale / 0.15);
}

Map<String, Map<String, List<List<int>>>> buildTreeLiftTable() {
  final out = <String, Map<String, List<List<int>>>>{};
  for (final kind in ['fir', 'snowy']) {
    final byX = <String, List<List<int>>>{};
    for (var x2 = -16; x2 <= 216; x2++) {
      final x = x2 / 2;
      for (var y2 = 0; y2 <= 216; y2++) {
        final y = y2 / 2;
        // приложение и так вешает только на хвою
        if (!xtCanHang(kind, x, y)) continue;
        final c = _center(kind, x, y);
        if (c == null || !xtUnderBox(c)) continue;
        for (var ny = y - 0.5; ny >= 20; ny -= 0.5) {
          final nc = _center(kind, x, ny);
          if (nc == null || !xtCanHang(kind, x, ny) || xtUnderBox(nc)) continue;
          (byX['$x2'] ??= []).add([y2, (ny * 2).round()]);
          break;
        }
      }
    }
    out[kind] = byX;
  }
  return out;
}

String treeLiftJs(Map<String, Map<String, List<List<int>>>> table) =>
    '// Сгенерировано test/tools/tree_lift_table.dart — руками не править.\n'
    '// Точки ёлки, где середину игрушки закрывает коробка, и куда их поднять:\n'
    '// {вид: {x·2: [[y·2, новое y·2], …]}}.\n'
    'module.exports = ${jsonEncode(table)};\n';

void main() {
  test('таблица подъёма для сервера', () {
    File(kTreeLiftJs).writeAsStringSync(treeLiftJs(buildTreeLiftTable()));
  });
}
