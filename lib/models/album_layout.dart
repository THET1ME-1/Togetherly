import 'package:flutter/painting.dart';

/// Раскладка альбома в пузыре чата (скрепка, 12.12.2026).
///
/// Кадры идут строками по 1–3 во всю ширину пузыря: в строке у всех одна
/// высота, ширины — по пропорциям. Разбиение на строки выбирается перебором
/// (динамикой) так, чтобы высоты строк были ближе к желаемой и одиночных
/// строк было поменьше — так альбом не превращается в ленту узких полосок.
/// Углы альбома крупные (как у пузыря), стыки между плитками — мелкие.
///
/// Раскладка зависит только от пропорций, поэтому у партнёра альбом встаёт
/// нужной формы сразу — по размерам из сообщения, ещё до картинок.
const double kAlbumGap = 3;
const double kAlbumOuterRadius = 18;
const double kAlbumInnerRadius = 4;
const double kAlbumMinRow = 72;
const double kAlbumMaxRow = 320;

class AlbumTile {
  const AlbumTile(this.rect, this.radius);
  final Rect rect;
  final BorderRadius radius;
}

class AlbumLayout {
  const AlbumLayout(this.tiles, this.size);
  final List<AlbumTile> tiles;
  final Size size;
}

AlbumLayout layoutAlbum(List<double> aspects, double width) {
  if (aspects.isEmpty) return const AlbumLayout([], Size.zero);
  // Слишком узкие и слишком широкие кадры сжимаем до разумного: панорама не
  // должна делать строку тонкой полоской, а длинный скрин — столбом.
  final a = [for (final x in aspects) (x.isFinite && x > 0 ? x : 1.0).clamp(0.5, 2.4)];

  if (a.length == 1) {
    final maxH = width * 1.25;
    var w = width, h = width / a[0];
    if (h > maxH) {
      h = maxH;
      w = (h * a[0]).clamp(width * 0.6, width);
    }
    return AlbumLayout(
      [AlbumTile(Rect.fromLTWH(0, 0, w, h), BorderRadius.circular(kAlbumOuterRadius))],
      Size(w, h),
    );
  }

  final target = (width * 0.5).clamp(kAlbumMinRow, kAlbumMaxRow);
  double rowHeight(int from, int to) {
    var sum = 0.0;
    for (var i = from; i < to; i++) {
      sum += a[i];
    }
    return (width - kAlbumGap * (to - from - 1)) / sum;
  }

  // best[i] — лучшая цена раскладки первых i кадров; cut[i] — начало
  // последней строки в ней.
  final n = a.length;
  final best = List<double>.filled(n + 1, double.infinity);
  final cut = List<int>.filled(n + 1, 0);
  best[0] = 0;
  for (var i = 1; i <= n; i++) {
    for (var k = 1; k <= 3 && k <= i; k++) {
      final h = rowHeight(i - k, i);
      var cost = (h - target) * (h - target);
      if (h > kAlbumMaxRow) cost += 1e6 * (h - kAlbumMaxRow);
      if (h < kAlbumMinRow) cost += 1e6 * (kAlbumMinRow - h);
      // Одиночная строка внутри альбома — только если иначе никак.
      if (k == 1) cost += target * target * 0.6;
      if (best[i - k] + cost < best[i]) {
        best[i] = best[i - k] + cost;
        cut[i] = i - k;
      }
    }
  }
  final rows = <(int, int)>[];
  for (var i = n; i > 0; i = cut[i]) {
    rows.insert(0, (cut[i], i));
  }

  final tiles = <AlbumTile>[];
  var y = 0.0;
  for (var r = 0; r < rows.length; r++) {
    final (from, to) = rows[r];
    final h = rowHeight(from, to).clamp(kAlbumMinRow, kAlbumMaxRow);
    final avail = width - kAlbumGap * (to - from - 1);
    var sum = 0.0;
    for (var i = from; i < to; i++) {
      sum += a[i];
    }
    var x = 0.0;
    for (var i = from; i < to; i++) {
      // Последняя плитка строки добирает остаток, чтобы строка сошлась ровно.
      final w = i == to - 1 ? width - x : avail * a[i] / sum;
      const big = Radius.circular(kAlbumOuterRadius);
      const small = Radius.circular(kAlbumInnerRadius);
      final top = r == 0, bottom = r == rows.length - 1;
      final left = i == from, right = i == to - 1;
      tiles.add(AlbumTile(
        Rect.fromLTWH(x, y, w, h),
        BorderRadius.only(
          topLeft: top && left ? big : small,
          topRight: top && right ? big : small,
          bottomLeft: bottom && left ? big : small,
          bottomRight: bottom && right ? big : small,
        ),
      ));
      x += w + kAlbumGap;
    }
    y += h + (r == rows.length - 1 ? 0 : kAlbumGap);
  }
  return AlbumLayout(tiles, Size(width, y));
}
