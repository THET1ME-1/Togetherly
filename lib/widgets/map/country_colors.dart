import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart' show Hct;

import '../../models/pair_countries.dart';
import '../../services/map/map_palette.dart';

/// Цвета стран — из темы человека. Самый яркий у «вместе»: этот цвет и
/// хочется растить. «Я» — он же, бледнее; партнёр — второй цвет темы, а если
/// тот сливается с первым, третий.
class CountryColors {
  const CountryColors({
    required this.together,
    required this.togetherSide,
    required this.me,
    required this.meSide,
    required this.partner,
    required this.partnerSide,
    required this.want,
    required this.wantSide,
    required this.land,
    required this.border,
    required this.water,
    required this.edge,
    required this.heart,
    required this.ink,
  });

  final Color together, togetherSide, me, meSide, partner, partnerSide, want, wantSide, land, border, water, edge, heart, ink;

  factory CountryColors.of(ColorScheme cs, MapPalette palette) {
    final dark = cs.brightness == Brightness.dark;
    final fill = palette.thread;
    final h = Hct.fromInt(fill.toARGB32());
    Color tone(double hue, double chroma, double t) => Color(Hct.from(hue, chroma, t).toInt());
    double apart(double a, double b) {
      final d = (a - b).abs() % 360;
      return d > 180 ? 360 - d : d;
    }

    // Серая тема (почти без цвета) — различаем светлотой и синевой.
    final chroma = h.chroma < 12 ? 6.0 : h.chroma;
    var hue2 = Hct.fromInt(cs.onSecondaryContainer.toARGB32()).hue;
    if (apart(hue2, h.hue) < 50) hue2 = Hct.fromInt(cs.tertiary.toARGB32()).hue;
    if (apart(hue2, h.hue) < 50) hue2 = (h.hue + 160) % 360;
    final t = h.tone.clamp(dark ? 52.0 : 38.0, dark ? 66.0 : 58.0);
    return CountryColors(
      together: tone(h.hue, chroma, t),
      togetherSide: tone(h.hue, chroma, t - 14),
      me: tone(h.hue, chroma * .5, dark ? 64 : 76),
      meSide: tone(h.hue, chroma * .5, dark ? 48 : 61),
      partner: tone(hue2, 34, dark ? 74 : 71),
      partnerSide: tone(hue2, 34, dark ? 57 : 56),
      // В тёмной — тоном, а не смесью с сушей: смесь сливалась с морем.
      want: dark ? tone(h.hue, chroma * .5, 45) : mixColor(palette.land, fill, .24),
      wantSide: dark ? tone(h.hue, chroma * .5, 31) : mixColor(palette.land, fill, .46),
      land: dark ? mixColor(palette.land, cs.onSurface, .13) : mixColor(palette.land, const Color(0xFFFFFFFF), .35),
      border: mixColor(palette.water, cs.onSurface, dark ? .1 : .12).withValues(alpha: dark ? .8 : .62),
      water: palette.water,
      edge: Colors.white.withValues(alpha: dark ? .25 : .55),
      heart: Hct.fromInt(tone(h.hue, chroma, t).toARGB32()).tone > 72 ? cs.surface : Colors.white,
      ink: cs.onSurface,
    );
  }

  /// Те же страны на сплошном фоне основного цвета — для картинки друзьям.
  CountryColors onPrimary(ColorScheme cs) {
    final p = cs.primary, o = cs.onPrimary;
    return CountryColors(
      together: o,
      togetherSide: mixColor(o, p, .3),
      me: mixColor(o, p, .42),
      meSide: mixColor(o, p, .62),
      partner: partner,
      partnerSide: partnerSide,
      want: mixColor(p, o, .2),
      wantSide: mixColor(p, o, .2),
      land: mixColor(p, o, .26),
      border: mixColor(p, o, .12),
      water: mixColor(p, Colors.black, .1),
      edge: o.withValues(alpha: .4),
      heart: p,
      ink: o,
    );
  }

  Color of(CountryKind k) => switch (k) {
        CountryKind.together => together,
        CountryKind.partner => partner,
        CountryKind.want || CountryKind.wantBoth || CountryKind.none => want,
        _ => me,
      };

  Color sideOf(CountryKind k) => switch (k) {
        CountryKind.together => togetherSide,
        CountryKind.partner => partnerSide,
        _ => meSide,
      };

  /// Заливка «оба, но порознь»: полоски двух цветов шириной [step].
  Shader stripes(Offset at, double step) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [me, me, partner, partner],
        stops: const [0, .5, .5, 1],
        tileMode: TileMode.repeated,
      ).createShader(Rect.fromLTWH(at.dx, at.dy, step, step));
}

/// Сердечко с центром в нуле, шириной около 12.
final Path kCountryHeart = Path()
  ..moveTo(0, 5.6)
  ..cubicTo(-6.5, 1, -7, -2.2, -5.6, -4.2)
  ..cubicTo(-4, -6.3, -1.2, -5.6, 0, -3.2)
  ..cubicTo(1.2, -5.6, 4, -6.3, 5.6, -4.2)
  ..cubicTo(7, -2.2, 6.5, 1, 0, 5.6)
  ..close();
