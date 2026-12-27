import 'package:flutter/material.dart';

import '../../l10n/trips_text.dart';
import '../../models/trip.dart';
import '../../theme/fonts.dart';
import '../map/country_colors.dart';
import '../map/country_panel.dart';
import '../storage_image.dart';

/// Поездка почтовой маркой: зубцы, фото (без него — силуэт страны), штемпель с
/// датами. Нарисована в 128×154 и растёт целиком: все марки одних пропорций.
class TripStamp extends StatelessWidget {
  const TripStamp({super.key, required this.trip, required this.kit, required this.number, this.photo, this.width = 128});

  final Trip trip;
  final CountryKit kit;

  /// Какое это посещение; 0 — не знаем.
  final int number;
  final String? photo;
  final double width;

  static double heightOf(double width) => width * 154 / 128;

  /// Мельче этого даты на штемпеле не прочесть — остаётся год.
  bool get _small => width < 90;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ink = Color.lerp(kit.colors.togetherSide, Colors.black, .28)!;
    final url = photo;
    final name = kit.nameOf(trip.code);
    return Semantics(
      image: true,
      label: [name, tripRange(trip)].where((s) => s.isNotEmpty).join(', '),
      child: ExcludeSemantics(
        child: MediaQuery.withNoTextScaling(
          child: SizedBox(
            width: width,
            height: heightOf(width),
            child: FittedBox(
              clipBehavior: Clip.none,
              child: SizedBox(
                width: 128,
                height: 154,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: ClipPath(
                        clipper: const _Teeth(),
                        child: ColoredBox(
                          color: Colors.white,
                          child: Stack(
                            children: [
                              Positioned(
                                left: 9,
                                top: 9,
                                width: 110,
                                height: 112,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(5),
                                  child: url == null
                                      ? _Silhouette(trip: trip, kit: kit)
                                      : StorageImage(
                                          imageUrl: url,
                                          fit: BoxFit.cover,
                                          memCacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
                                          fadeInDuration: const Duration(milliseconds: 180),
                                          placeholder: (_, _) => _Silhouette(trip: trip, kit: kit),
                                          errorWidget: (_, _, _) => _Silhouette(trip: trip, kit: kit),
                                        ),
                                ),
                              ),
                              Positioned(
                                left: 10,
                                right: 10,
                                top: 127,
                                height: 16,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(name,
                                              style: AppFonts.unbounded(size: 10.5, weight: 700, color: const Color(0xFF241A1B))),
                                        ),
                                      ),
                                    ),
                                    if (number > 0) ...[
                                      const SizedBox(width: 5),
                                      Text('$number',
                                          style: AppFonts.unbounded(size: 10.5, weight: 700, color: kit.colors.together)),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (trip.start != null)
                      Positioned(
                        right: _small ? -12 : -9,
                        top: -12,
                        width: _small ? 72 : 66,
                        height: _small ? 72 : 66,
                        child: _Postmark(trip: trip, ink: ink, small: _small, paper: cs.brightness == Brightness.dark ? .97 : .95),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Silhouette extends StatelessWidget {
  const _Silhouette({required this.trip, required this.kit});

  final Trip trip;
  final CountryKit kit;

  @override
  Widget build(BuildContext context) {
    final shape = kit.shapes.byCode[trip.code];
    final c = kit.colors;
    final mine = trip.both ? c.together : (trip.who == kit.partnerUid ? c.partner : c.me);
    return ColoredBox(
      color: mine,
      child: shape == null
          ? const SizedBox.expand()
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
              child: CustomPaint(size: Size.infinite, painter: _WhitePiece(shape.silhouette.path, shape.silhouette.size, mine)),
            ),
    );
  }
}

class _WhitePiece extends CustomPainter {
  _WhitePiece(this.path, this.box, this.ground);

  final Path path;
  final Size box;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    const deep = 6.0;
    final k = [size.width / box.width, (size.height - deep) / box.height].reduce((a, b) => a < b ? a : b);
    canvas.translate((size.width - box.width * k) / 2, (size.height - deep - box.height * k) / 2);
    final side = Paint()..color = Color.lerp(Colors.white, ground, .38)!;
    void at(double dy, Paint paint) {
      canvas.save();
      canvas.translate(0, dy);
      canvas.scale(k);
      canvas.drawPath(path, paint);
      canvas.restore();
    }

    for (var d = deep; d > 0; d -= 1) {
      at(d, side);
    }
    at(0, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_WhitePiece old) => old.path != path || old.ground != ground;
}

/// Штемпель: два кольца и даты внутри.
class _Postmark extends StatelessWidget {
  const _Postmark({required this.trip, required this.ink, required this.small, required this.paper});

  final Trip trip;
  final Color ink;
  final bool small;
  final double paper;

  @override
  Widget build(BuildContext context) {
    final a = trip.start!, b = trip.end!;
    final lines = [
      if (!small && trip.exact == TripExact.day) ...[dayStampText(a), if (b != a) dayStampText(b)],
      if (!small && trip.exact == TripExact.month) monthShort(a.month),
      '${b.year}',
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: paper),
        border: Border.all(color: ink, width: small ? 3 : 2),
      ),
      child: Padding(
        padding: EdgeInsets.all(small ? 5 : 4.5),
        child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, border: small ? null : Border.all(color: ink)),
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(small ? 1 : 5),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (i, s) in lines.indexed)
                      Text(s,
                          style: AppFonts.unbounded(
                              size: small ? 17 : (i == lines.length - 1 && lines.length > 1 ? 8.2 : 9.2),
                              weight: 700,
                              height: 1.22,
                              color: ink)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Зубцы: полукруглые вырезы по краям ровным шагом.
class _Teeth extends CustomClipper<Path> {
  const _Teeth();

  @override
  Path getClip(Size size) {
    const r = 3.1;
    final w = size.width, h = size.height;
    final nx = (w / (r * 3.1)).round(), ny = (h / (r * 3.1)).round();
    final holes = Path();
    for (var i = 0; i < nx; i++) {
      final x = (i + .5) * w / nx;
      holes.addOval(Rect.fromCircle(center: Offset(x, 0), radius: r));
      holes.addOval(Rect.fromCircle(center: Offset(x, h), radius: r));
    }
    for (var i = 0; i < ny; i++) {
      final y = (i + .5) * h / ny;
      holes.addOval(Rect.fromCircle(center: Offset(0, y), radius: r));
      holes.addOval(Rect.fromCircle(center: Offset(w, y), radius: r));
    }
    return Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), holes);
  }

  @override
  bool shouldReclip(_Teeth old) => false;
}

/// Кто был — точкой своего цвета и словом.
class TripWho extends StatelessWidget {
  const TripWho({super.key, required this.trip, required this.kit});

  final Trip trip;
  final CountryKit kit;

  static String label(Trip t, CountryKit kit) => t.both
      ? tr('bothOfUs')
      : t.who == kit.partnerUid
          ? tr('onlyPartner', {'name': kit.partnerName})
          : tr('onlyMe');

  @override
  Widget build(BuildContext context) {
    final CountryColors c = kit.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: trip.both ? c.together : (trip.who == kit.partnerUid ? c.partner : c.me),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(label(trip, kit),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.onest(size: 13.5, weight: 650, color: Theme.of(context).colorScheme.onSurface)),
        ),
      ],
    );
  }
}
