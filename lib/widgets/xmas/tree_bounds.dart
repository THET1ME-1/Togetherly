// Собран test/tools/tree_bounds.dart — руками не править.
import 'dart:ui' show Rect;

/// Края слоёв ёлки в единицах холста: `вид|гирлянда|слой`. Рисунок не
/// меняется, поэтому на телефоне их не меряют: замер — 18 рисований с чтением
/// точек с видеочипа — стоил паузы при каждом входе (25.12.2026).
const Map<String, Rect> kXtLayerBounds = {
  'fir|true|base': Rect.fromLTRB(38.5, 73, 81.5, 112),
  'fir|true|star': Rect.fromLTRB(48.5, 1, 67.5, 21.5),
  'fir|true|t0': Rect.fromLTRB(41.5, 14.5, 74.5, 49.5),
  'fir|true|t1': Rect.fromLTRB(34.5, 24.5, 82, 65.5),
  'fir|true|t2': Rect.fromLTRB(27.5, 37, 89, 83),
  'fir|true|t3': Rect.fromLTRB(20, 49.5, 96, 102),
  'fir|false|base': Rect.fromLTRB(38.5, 73, 81.5, 112),
  'fir|false|star': Rect.fromLTRB(48.5, 1, 67.5, 21.5),
  'fir|false|t0': Rect.fromLTRB(41.5, 14.5, 74.5, 49.5),
  'fir|false|t1': Rect.fromLTRB(34.5, 24.5, 82, 65.5),
  'fir|false|t2': Rect.fromLTRB(27.5, 37, 89, 83),
  'fir|false|t3': Rect.fromLTRB(20, 49.5, 96, 102),
  'snowy|true|base': Rect.fromLTRB(31, 73, 85, 116),
  'snowy|true|star': Rect.fromLTRB(48.5, 1, 67.5, 21.5),
  'snowy|true|t0': Rect.fromLTRB(41.5, 14.5, 74.5, 49.5),
  'snowy|true|t1': Rect.fromLTRB(34.5, 25, 82, 65.5),
  'snowy|true|t2': Rect.fromLTRB(27.5, 37, 89, 83),
  'snowy|true|t3': Rect.fromLTRB(20, 49.5, 96, 102),
  'snowy|false|base': Rect.fromLTRB(31, 73, 85, 116),
  'snowy|false|star': Rect.fromLTRB(48.5, 1, 67.5, 21.5),
  'snowy|false|t0': Rect.fromLTRB(41.5, 14.5, 74.5, 49.5),
  'snowy|false|t1': Rect.fromLTRB(34.5, 25, 82, 65.5),
  'snowy|false|t2': Rect.fromLTRB(27.5, 37, 89, 83),
  'snowy|false|t3': Rect.fromLTRB(20, 49.5, 96, 102),
};
