import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import '../../../dict_strings.dart' show trKey;
import '../../../models/chat_attachment.dart';
import '../../../services/chat/nearby_places.dart' show distanceLabel;
import '../../../services/locale_service.dart';
import '../../../services/map/map_tiles.dart';
import '../../../theme/profile_theme.dart';
import '../../../theme/theme_scope.dart';

/// Ссылка «Открыть в картах»: на Android — `geo:` (выберет любое приложение
/// карт), на iPhone — Apple Maps.
Uri mapsLinkFor(double lat, double lng, String label, {required bool ios}) {
  final q = label.isEmpty ? '$lat,$lng' : '$lat,$lng(${Uri.encodeComponent(label)})';
  return ios
      ? Uri.https('maps.apple.com', '/', {'ll': '$lat,$lng', 'q': label.isEmpty ? '$lat,$lng' : label})
      : Uri.parse('geo:$lat,$lng?q=$q');
}

/// Имя снимка карты: точка (до ~1 м), палитра темы, размер в пикселях.
String placeSnapKey(LatLng c, String palette, int w, int h) =>
    '${c.latitude.toStringAsFixed(5)}_${c.longitude.toStringAsFixed(5)}_${palette}_${w}x$h';

/// Снимок с картой, а не пустой фон. Пока плитки не легли, кадр — сплошной
/// цвет суши ([background]); легли — хотя бы двадцатая часть точек от него
/// отличается (дорога, вода, парк, подписи). Однотонный парк или море тоже
/// проходят: они не цвета суши.
bool snapLooksDrawn(Uint8List rgba, {required Color background, int step = 97}) {
  final br = (background.r * 255).round(), bg = (background.g * 255).round(), bb = (background.b * 255).round();
  var samples = 0, differ = 0;
  for (var i = 0; i + 3 < rgba.length; i += step * 4) {
    samples++;
    if ((rgba[i] - br).abs() + (rgba[i + 1] - bg).abs() + (rgba[i + 2] - bb).abs() > 18) differ++;
  }
  return samples > 0 && differ * 20 >= samples;
}

/// Карта в пузыре — без жестов, в цветах темы.
///
/// Векторная карта дорога каждый кадр, а лента её только двигает, поэтому
/// карта точки рисуется один раз: через несколько секунд после появления с
/// неё снимается картинка (`cache/map_snaps`, по точке, палитре и размеру),
/// и дальше пузырь показывает её. Булавка рисуется поверх — снимок без неё.
/// Живое место ([follow]) двигает одну и ту же карту за точкой, не
/// пересоздавая её.
class PlaceMap extends StatefulWidget {
  const PlaceMap({super.key, required this.center, this.marker, this.height = 150, this.follow = false});

  final LatLng center;
  final Widget? marker;
  final double height;
  final bool follow;

  /// В тестах вместо карты — заливка: плиткам нужна сеть.
  @visibleForTesting
  static bool debugNoMap = false;

  static final Set<String> _onDisk = {};

  @override
  State<PlaceMap> createState() => _PlaceMapState();
}

class _PlaceMapState extends State<PlaceMap> {
  final _boundary = GlobalKey();
  final _map = MapController();
  bool _mapReady = false;
  String _key = '';
  String? _snapPath;
  Timer? _shot;
  int _tries = 0;

  @override
  void didUpdateWidget(PlaceMap old) {
    super.didUpdateWidget(old);
    if (widget.follow && _mapReady && old.center != widget.center) {
      _map.move(widget.center, _map.camera.zoom);
    }
  }

  @override
  void dispose() {
    _shot?.cancel();
    super.dispose();
  }

  Future<File> _file(String key) async =>
      File('${(await getTemporaryDirectory()).path}/map_snaps/$key.png');

  /// Есть ли уже снимок этой карты; нет — снять, когда плитки лягут.
  Future<void> _prepare(String key) async {
    if (key == _key) return;
    _key = key;
    _snapPath = null;
    _shot?.cancel();
    final f = await _file(key);
    if (!mounted || key != _key) return;
    if (PlaceMap._onDisk.contains(key) || await f.exists()) {
      PlaceMap._onDisk.add(key);
      setState(() => _snapPath = f.path);
      return;
    }
    _tries = 0;
    _schedule();
  }

  void _schedule() {
    _shot?.cancel();
    _shot = Timer(Duration(milliseconds: 3500 + _tries * 3000), _capture);
  }

  Future<void> _capture() async {
    final key = _key;
    final ro = _boundary.currentContext?.findRenderObject();
    if (!mounted || ro is! RenderRepaintBoundary) return;
    try {
      final image = await ro.toImage(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (raw == null || !snapLooksDrawn(raw.buffer.asUint8List(), background: mapBackground(context.appTheme))) {
        image.dispose();
        // Плитки ещё не легли (или нет сети) — ещё две попытки, потом живая
        // карта так и остаётся до следующего показа.
        if (++_tries < 3 && mounted) _schedule();
        return;
      }
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (png == null) return;
      final f = await _file(key);
      await f.parent.create(recursive: true);
      await f.writeAsBytes(png.buffer.asUint8List(), flush: true);
      PlaceMap._onDisk.add(key);
      if (mounted && key == _key) setState(() => _snapPath = f.path);
    } catch (_) {
      // Снимок не вышел — карта остаётся живой, ничего не ломается.
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pin = widget.marker ?? Icon(Icons.location_on_rounded, size: 38, color: cs.primary);
    // Остриё булавки — в центре карты; свой значок (точка живого места)
    // стоит центром.
    final overlay = IgnorePointer(
      child: Center(
        child: widget.marker == null ? Transform.translate(offset: const Offset(0, -19), child: pin) : pin,
      ),
    );
    if (PlaceMap.debugNoMap) {
      return SizedBox(
        height: widget.height,
        child: Stack(children: [Positioned.fill(child: ColoredBox(color: cs.surfaceContainerHigh)), overlay]),
      );
    }
    final t = context.appTheme;
    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(builder: (context, box) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        if (!widget.follow) {
          final key = placeSnapKey(widget.center, MapTiles.paletteOf(t).key,
              (box.maxWidth * dpr).round(), (widget.height * dpr).round());
          if (key != _key) WidgetsBinding.instance.addPostFrameCallback((_) => _prepare(key));
        }
        final snap = _snapPath;
        final base = snap != null && !widget.follow
            ? Image.file(File(snap), fit: BoxFit.cover, gaplessPlayback: true,
                errorBuilder: (_, _, _) {
                  // Снимок стёрли очисткой памяти — снять заново.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    PlaceMap._onDisk.remove(_key);
                    if (mounted) {
                      setState(() {
                        _snapPath = null;
                        _key = '';
                      });
                    }
                  });
                  return ColoredBox(color: mapBackground(t));
                })
            : RepaintBoundary(
                key: _boundary,
                child: IgnorePointer(
                  child: FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCenter: widget.center,
                      initialZoom: 15,
                      backgroundColor: mapBackground(t),
                      interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                      onMapReady: () => _mapReady = true,
                    ),
                    children: [ThemedMapLayer(theme: t)],
                  ),
                ),
              );
        return Stack(fit: StackFit.expand, children: [base, overlay]);
      }),
    );
  }
}

TextStyle _title(Color fg) =>
    TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 14.5, fontWeight: FontWeight.w700, color: fg);
TextStyle _subStyle(Color fg) =>
    TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 12.5, color: fg.withValues(alpha: 0.75));

/// Точка на карте в ленте: карта, название и адрес; касание — в карты.
class PlaceBubble extends StatelessWidget {
  const PlaceBubble({super.key, required this.att, required this.foreground, required this.onOpen, this.meters});

  final ChatAttachment att;
  final Color foreground;
  final VoidCallback onOpen;

  /// Сколько от этого телефона; null — неизвестно (нет доступа к месту).
  final double? meters;

  @override
  Widget build(BuildContext context) {
    final title = att.title.isNotEmpty ? att.title : trKey('ca.fbPlaceBare');
    final addr = att.addr != att.title ? att.addr : '';
    final m = meters;
    final dist = m == null ? '' : distanceLabel(m, LocaleService.instance.language.code);
    // «ул. Пушкина, 12 · 1,4 км от тебя»
    final sub = dist.isEmpty
        ? addr
        : (addr.isEmpty
            ? trKey('ca.fromYou').replaceAll('{d}', dist)
            : trKey('ca.addrFromYou').replaceAll('{addr}', addr).replaceAll('{d}', dist));
    return Semantics(
      button: true,
      label: '$title. ${trKey('ca.openMap')}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: PlaceMap(center: LatLng(att.lat, att.lng)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: _title(foreground)),
                  if (sub.isNotEmpty)
                    Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: _subStyle(foreground)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Живое место — экран 5 макета: значок с ореолом, «Аня делится, где она»,
/// «Ещё 47 мин · открыть на карте». Касание открывает карты на последней
/// точке; по сроку — «больше не делится». У автора — «Остановить».
class LiveBubble extends StatefulWidget {
  const LiveBubble({
    super.key,
    required this.att,
    required this.foreground,
    required this.title,
    required this.points,
    required this.onOpen,
    this.onStop,
    this.clock,
  });

  final ChatAttachment att;
  final Color foreground;

  /// «Аня делится, где она» или «Ты делишься, где ты».
  final String title;
  final Stream<LatLng?> points;

  /// Открыть карты на последней известной точке.
  final ValueChanged<LatLng> onOpen;

  /// Есть только у автора, пока срок не вышел.
  final VoidCallback? onStop;
  final DateTime Function()? clock;

  @override
  State<LiveBubble> createState() => _LiveBubbleState();
}

class _LiveBubbleState extends State<LiveBubble> {
  StreamSubscription<LatLng?>? _sub;
  LatLng? _point;
  Timer? _end;

  DateTime get _now => (widget.clock ?? DateTime.now)();
  bool get _live => _now.millisecondsSinceEpoch < widget.att.until;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(LiveBubble old) {
    super.didUpdateWidget(old);
    if (old.points != widget.points || old.att.until != widget.att.until) _listen();
  }

  void _listen() {
    _sub?.cancel();
    _end?.cancel();
    if (!_live) return;
    _sub = widget.points.listen((p) {
      if (p != null && mounted && _live) setState(() => _point = p);
    });
    _tick();
  }

  /// «Ещё 47 мин» меняется раз в минуту: один таймер на ближайшую смену
  /// минуты, а не тикающие часы. По сроку — «больше не делится».
  void _tick() {
    _end?.cancel();
    final left = widget.att.until - _now.millisecondsSinceEpoch;
    if (left <= 0) {
      _sub?.cancel();
      return;
    }
    final next = left % 60000 == 0 ? 60000 : left % 60000;
    _end = Timer(Duration(milliseconds: next), () {
      if (!mounted) return;
      setState(() {});
      _tick();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _end?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.foreground;
    final live = _live;
    final at = _point ?? LatLng(widget.att.lat, widget.att.lng);
    final dark = Theme.of(context).colorScheme.brightness == Brightness.dark;
    final tint = dark ? const Color(0xFF1F3A24) : const Color(0xFFD9F1DD);
    const ink = Color(0xFF2F7A3B);
    final left = ((widget.att.until - _now.millisecondsSinceEpoch) / 60000).ceil();
    // «Ещё 47 мин», «Ещё 7 ч 59 мин», «Ещё 8 ч».
    final sub = !live
        ? trKey('ca.liveEnded')
        : left < 60
            ? trKey('ca.liveLeft').replaceAll('{min}', '$left')
            : (left % 60 == 0
                ? trKey('ca.liveLeftH').replaceAll('{h}', '${left ~/ 60}')
                : trKey('ca.liveLeftHM').replaceAll('{h}', '${left ~/ 60}').replaceAll('{min}', '${left % 60}'));
    return Semantics(
      button: true,
      label: '${widget.title}. $sub',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onOpen(at),
        child: Row(
          children: [
            // Значок с мягким ореолом, пока делится; после срока — серый.
            Container(
              key: ValueKey('live-point-${at.latitude},${at.longitude}'),
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: live ? tint : fg.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border: live ? Border.all(color: ink.withValues(alpha: 0.18), width: 4) : null,
              ),
              child: Icon(live ? Icons.near_me_rounded : Icons.location_off_rounded,
                  size: 22, color: live ? ink : fg.withValues(alpha: 0.6)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: _title(fg)),
                  Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: _subStyle(fg)),
                ],
              ),
            ),
            if (live && widget.onStop != null)
              TextButton(
                onPressed: widget.onStop,
                style: TextButton.styleFrom(foregroundColor: fg, minimumSize: const Size(0, 36)),
                child: Text(trKey('ca.liveStop')),
              ),
          ],
        ),
      ),
    );
  }
}
