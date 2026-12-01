import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/xmas_tree.dart';
import 'package:love_app/models/xmas_tree_geometry.dart';
import 'package:love_app/widgets/xmas/tree_stage.dart';

/// Размер игрушки на ёлке (01.12.2026, владелец: «сделаешь функцию изменения
/// размера ёлочных игрушек на ёлке, удобно»). Хранится у записи `tree_toys`,
/// старые записи и сборки без него — обычный размер.
void main() {
  group('размер из записи', () {
    TreeToy? of(Object? size) => TreeToy.fromJson({'id': 't1', 'toy': 'red', 'x': 50, 'y': 60, 'size': ?size});

    test('нет поля или ноль — обычный размер', () {
      expect(of(null)!.size, 1);
      expect(of(0)!.size, 1);
      expect(of('big')!.size, 1);
    });

    test('за пределами — до ближайшего края', () {
      expect(of(9)!.size, kXtToySizeMax);
      expect(of(0.1)!.size, kXtToySizeMin);
      expect(of(1.3)!.size, 1.3);
    });

    test('сдвиг сохраняет размер, смена размера — место', () {
      final t = of(1.4)!;
      expect(t.moved(40, 50).size, 1.4);
      final r = t.resized(0.8);
      expect((r.x, r.y, r.size, r.id, r.toy), (50.0, 60.0, 0.8, 't1', 'red'));
    });

    test('новый размер ложится на шаг и в пределы', () {
      expect(xtToySizeStep(1.234), 1.25);
      expect(xtToySizeStep(3), kXtToySizeMax);
      expect(xtToySizeStep(0), kXtToySizeMin);
    });
  });

  test('увеличенную игрушку берут и за низ: она висит ниже подвеса', () {
    const kind = 'fir';
    final a = xtAnchor(kind, 50, 62)!;
    final h = xtHangPoint(kind, a);
    final k = h.scale / 0.15;
    // точка ниже середины обычной игрушки на 3,5k + 7 единиц
    final below = h.screen + Offset(0, 7 * k * 1.5 + 7);
    const small = TreeToy(id: 's', toy: 'red', x: 50, y: 62, author: 'me');
    expect(xtToyAt(kind, [small], below), isNull);
    expect(xtToyAt(kind, [small.resized(1.5)], below)?.id, 's');
  });
}
