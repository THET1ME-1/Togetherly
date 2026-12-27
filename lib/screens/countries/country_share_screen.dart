import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart' show Share, XFile;

import '../../dict_strings.dart' show trKey;
import '../../l10n/where_places_text.dart';
import '../../models/globe_math.dart';
import '../../models/pair_countries.dart';
import '../../services/locale_service.dart';
import '../../services/map/map_palette.dart';
import '../../theme/fonts.dart';
import '../../utils/share_origin.dart';
import '../../widgets/common/app_dialog.dart';
import '../../widgets/map/country_layer.dart';
import '../../widgets/map/country_panel.dart';
import '../../widgets/map/globe_view.dart';

/// Картинка для друзей: сколько стран на двоих и глобус с ними.
class CountryShareScreen extends StatefulWidget {
  const CountryShareScreen({super.key, required this.kit, required this.theme, required this.palette});

  final CountryKit kit;
  final ThemeData theme;
  final MapPalette palette;

  @override
  State<CountryShareScreen> createState() => _CountryShareScreenState();
}

class _CountryShareScreenState extends State<CountryShareScreen> {
  final _shot = GlobalKey();
  bool _busy = false;

  Future<void> _share() async {
    // Якорь для поповера iPad снимаем до первого await: дальше контекст уедет.
    final origin = shareOriginFromContext(context);
    setState(() => _busy = true);
    try {
      final box = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 1080 / box.size.width);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/togetherly_countries_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(data!.buffer.asUint8List());
      await Share.shareXFiles([XFile(file.path)], sharePositionOrigin: origin);
    } catch (e) {
      debugPrint('страны: поделиться не вышло: $e');
      if (mounted) AppSnack.error(context, LocaleService.current.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.theme.colorScheme;
    return Theme(
      data: widget.theme,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Material(
                      color: cs.surfaceContainerHigh,
                      shape: const CircleBorder(),
                      child: IconButton(
                        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
                        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.arrow_back_rounded, color: cs.onSurface),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(trKey('wc.picture'), style: AppFonts.unbounded(size: 18, weight: 700, color: cs.onSurface)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: FittedBox(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: RepaintBoundary(
                        key: _shot,
                        child: CountryPoster(kit: widget.kit, scheme: cs, palette: widget.palette),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('country-share-send'),
                  onPressed: _busy ? null : _share,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    shape: const StadiumBorder(),
                    textStyle: AppFonts.onest(size: 16, weight: 700),
                  ),
                  child: Text(trKey('wc.send')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Сама картинка, 320×568. Шрифт телефона её не меняет.
class CountryPoster extends StatelessWidget {
  const CountryPoster({super.key, required this.kit, required this.scheme, required this.palette});

  final CountryKit kit;
  final ColorScheme scheme;
  final MapPalette palette;

  @override
  Widget build(BuildContext context) {
    final d = kit.data;
    final together = d.count(CountryFilter.together);
    // Общих ещё нет — считаем все, где был хоть один.
    final n = together > 0 ? together : d.where((k) => k.visited).length;
    final word = wpCount('countries', n).replaceFirst('$n', '').trim();
    final ink = scheme.onPrimary;
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: 320,
        height: 568,
        child: ColoredBox(
          color: scheme.primary,
          child: Stack(
            children: [
              Positioned.fill(child: CustomPaint(painter: _PosterGlobe(kit, scheme, palette))),
              Positioned(
                left: 22,
                right: 22,
                top: 26,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          Text('$n', style: AppFonts.unbounded(size: 84, weight: 800, height: 1, color: ink)),
                          const SizedBox(width: 14),
                          Text('$word\n${trKey('wc.forTwo')}',
                              style: AppFonts.unbounded(size: 19, weight: 700, height: 1.3, color: ink)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${trKey('wc.me')} ${d.count(CountryFilter.me)}, ${kit.partnerName} ${d.count(CountryFilter.partner)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.onest(size: 14, weight: 650, color: ink.withValues(alpha: .86)),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 18,
                child: Text('Togetherly',
                    textAlign: TextAlign.center, style: AppFonts.unbounded(size: 13, weight: 700, color: ink)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PosterGlobe extends CustomPainter {
  _PosterGlobe(this.kit, this.scheme, this.palette);

  final CountryKit kit;
  final ColorScheme scheme;
  final MapPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final kinds = {
      for (final e in kit.data.kinds.entries)
        if (e.value.visited) e.key: e.value,
    };
    final view = viewOfCountries(kit, kinds.keys, size.width, near: 1.05, far: .47);
    final colors = kit.colors.onPrimary(scheme);
    final r = view.radius;
    canvas.clipRect(Offset.zero & size);
    // Верх шара — под счётом, а сами страны — в середине картинки: шар
    // повёрнут к зрителю выше своей середины.
    final middle = math.max(355.0, 190 + r);
    final turn = math.asin(((middle - 385) / r).clamp(0.0, .8)) * 180 / math.pi;
    GlobePainter(
      scene: GlobeScene.globe(GlobeFrame(
        lat: view.lat - turn,
        lon: view.lon,
        radius: r,
        center: Offset(size.width / 2, middle),
        tilt: 0,
      )),
      land: const [],
      palette: palette,
      water: colors.water,
      arc: const [],
      arcOpacity: 0,
      countries: CountryLayer(shapes: kit.shapes, kinds: kinds, colors: colors, hearts: 1),
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(_PosterGlobe old) => old.kit != kit || old.scheme != scheme;
}

/// Вид на шар, где эти страны видны все разом: середина между ними, радиус
/// по разбросу — от [far] до [near] ширины экрана.
GlobeView viewOfCountries(CountryKit kit, Iterable<String> codes, double width, {double near = 1.45, double far = .42}) {
  final shapes = [
    for (final c in codes)
      ?kit.shapes.byCode[c],
  ];
  var sum = const Vec3(0, 0, 0);
  for (final s in shapes) {
    sum = sum + s.pin;
  }
  if (shapes.isEmpty || sum.length < 1e-6) return GlobeView(lat: 30, lon: 15, radius: far * width);
  final m = sum.normalized;
  var spread = 0.0;
  for (final s in shapes) {
    spread = math.max(spread, math.acos(s.pin.dot(m).clamp(-1.0, 1.0)) + s.size * math.pi / 360);
  }
  return GlobeView(
    lat: (math.asin(m.z.clamp(-1.0, 1.0)) * 180 / math.pi).clamp(-70.0, 70.0),
    lon: math.atan2(m.y, m.x) * 180 / math.pi,
    radius: (.36 * width / math.max(math.sin(math.min(spread, math.pi / 2)), 1e-3)).clamp(far * width, near * width),
  );
}
