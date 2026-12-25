import 'package:flutter/widgets.dart';

/// Где стоит стикер, пока играет его эффект.
///
/// Страница готовит эффект сотни миллисекунд, а лента в это время едет к
/// новому сообщению. Место бралось один раз, до подготовки, и Ту вставал на
/// высоту стикера ниже, наполовину под поле ввода (25.12.2026).
class StickerAnchor {
  StickerAnchor(this._rect, this._pixels);

  /// Место стикера, под которое страница готовила эффект.
  final Rect _rect;
  double _base = 0;
  double _pixels;

  /// Перед самым началом: насколько стикер уехал, пока готовились. [now] —
  /// где он сейчас, [pixels] — прокрутка ленты в этот миг.
  double settle(Rect? now, double pixels) {
    if (now != null) _base = now.top - _rect.top;
    _pixels = pixels;
    return _base;
  }

  /// Ленту листают во время эффекта: на сколько сдвинуть его от места
  /// подготовки.
  double shift(double pixels) => _base - (pixels - _pixels);
}

/// Дождаться, пока стикер встанет на место целиком внутри ленты. `false` —
/// за [limit] так и не встал (человек читает историю выше): играть сам
/// эффект не должен, его никто не увидит.
Future<bool> stickerSettled({
  required Rect? Function() sticker,
  required Rect? Function() feed,
  Duration step = const Duration(milliseconds: 50),
  int still = 4,
  Duration limit = const Duration(milliseconds: 1800),
}) async {
  Rect? last;
  var same = 0;
  for (var left = limit; left > Duration.zero; left -= step) {
    final r = sticker(), f = feed();
    final inside = r != null && f != null && r.top >= f.top - 1 && r.bottom <= f.bottom + 1;
    same = inside && last != null && (r.top - last.top).abs() < 0.5 ? same + 1 : 0;
    if (same >= still) return true;
    last = r;
    await Future<void>.delayed(step);
  }
  return false;
}
