import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/album_layout.dart';

/// Раскладка альбома плитками (скрепка, 12.12.2026): кадры строками по 1–3,
/// строки во всю ширину, без пустот, высоты в разумных пределах, углы —
/// крупные снаружи, мелкие внутри.
void main() {
  const w = 250.0;

  test('одно горизонтальное фото — во всю ширину по своей пропорции', () {
    final l = layoutAlbum([4 / 3], w);
    expect(l.tiles.single.rect, const Rect.fromLTWH(0, 0, 250, 187.5));
    expect(l.size, const Size(250, 187.5));
  });

  test('одно вертикальное — не выше 1,25 ширины и не уже 0,6', () {
    final l = layoutAlbum([9 / 16], w);
    final r = l.tiles.single.rect;
    expect(r.height, closeTo(w * 1.25, 0.01));
    expect(r.width, greaterThanOrEqualTo(w * 0.6 - 0.01));
  });

  test('без размеров — квадрат', () {
    final l = layoutAlbum([1], w);
    expect(l.tiles.single.rect.size, const Size(250, 250));
  });

  for (var n = 2; n <= 10; n++) {
    test('$n кадров: строки во всю ширину, без наложений, высоты в пределах', () {
      final rnd = math.Random(n);
      final aspects = [for (var i = 0; i < n; i++) 0.5 + rnd.nextDouble() * 1.6];
      final l = layoutAlbum(aspects, w);
      expect(l.tiles.length, n);

      // Строки: плитки с одним верхом.
      final rows = <double, List<AlbumTile>>{};
      for (final t in l.tiles) {
        rows.putIfAbsent(t.rect.top.roundToDouble(), () => []).add(t);
      }
      for (final row in rows.values) {
        expect(row.length, inInclusiveRange(1, 3));
        final width = row.fold<double>(0, (s, t) => s + t.rect.width) + kAlbumGap * (row.length - 1);
        expect(width, closeTo(w, 0.6));
        for (final t in row) {
          expect(t.rect.height, inInclusiveRange(kAlbumMinRow - 0.01, kAlbumMaxRow + 0.01));
        }
      }
      for (var i = 0; i < n; i++) {
        for (var j = i + 1; j < n; j++) {
          final a = l.tiles[i].rect.deflate(0.5), b = l.tiles[j].rect.deflate(0.5);
          expect(a.overlaps(b), isFalse, reason: 'плитки $i и $j наложились');
        }
      }
      // Порядок сохраняется: слева направо, сверху вниз.
      for (var i = 1; i < n; i++) {
        final p = l.tiles[i - 1].rect, c = l.tiles[i].rect;
        expect(c.top > p.top + 0.5 || (c.top - p.top).abs() < 0.5 && c.left > p.left, isTrue);
      }
    });
  }

  test('углы: снаружи крупные, внутри мелкие', () {
    final l = layoutAlbum([1, 1, 1, 1, 1], w);
    final first = l.tiles.first.radius, last = l.tiles.last.radius;
    expect(first.topLeft, const Radius.circular(kAlbumOuterRadius));
    expect(last.bottomRight, const Radius.circular(kAlbumOuterRadius));
    expect(first.bottomRight, const Radius.circular(kAlbumInnerRadius));
  });

  test('одно и то же на входе — одно и то же на выходе', () {
    final a = layoutAlbum([1.2, 0.8, 1.5, 1], w), b = layoutAlbum([1.2, 0.8, 1.5, 1], w);
    expect([for (final t in a.tiles) t.rect], [for (final t in b.tiles) t.rect]);
  });
}
