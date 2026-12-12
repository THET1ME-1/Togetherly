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

/// Снимок с картой, а не пустой фон: плитки успели лечь, если на кадре
/// набралось хотя бы с десяток разных цветов.
bool snapLooksDrawn(Uint8List rgba, {int step = 97}) {
  final seen = <int>{};
  for (var i = 0; i + 3 < rgba.length; i += step * 4) {
    seen.add((rgba[i] >> 3) << 10 | (rgba[i + 1] >> 3) << 5 | (rgba[i + 2] >> 3));
    if (seen.length >= 10) return true;
  }
  return false;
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
      if (raw == null || !snapLooksDrawn(raw.buffer.asUint8List())) {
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
TextStyle _sub(Color fg) =>
    TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 12.5, color: fg.withValues(alpha: 0.75));

/// Точка на карте в ленте: карта, название и адрес; касание — в карты.
class PlaceBubble extends StatelessWidget {
  const PlaceBubble({super.key, required this.att, required this.foreground, required this.onOpen});

  final ChatAttachment att;
  final Color foreground;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final title = att.title.isNotEmpty ? att.title : trKey('ca.fbPlaceBare');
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
                  if (att.addr.isNotEmpty && att.addr != att.title)
                    Text(att.addr, maxLines: 2, overflow: TextOverflow.ellipsis, style: _sub(foreground)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Живое место: точка едет за человеком до срока; по сроку — «больше не
/// делится», последняя точка остаётся. У автора — «Остановить».
class LiveBubble extends StatefulWidget {
  const LiveBubble({
    super.key,
    required this.att,
    required this.foreground,
    required this.points,
    required this.onOpen,
    this.onStop,
    this.clock,
  });

  final ChatAttachment att;
  final Color foreground;
  final Stream<LatLng?> points;
  final VoidCallback onOpen;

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
    // Один таймер на срок, а не тикающие часы: в нужную минуту пузырь
    // перерисуется в «больше не делится».
    final left = widget.att.until - _now.millisecondsSinceEpoch;
    _end = Timer(Duration(milliseconds: left), () {
      _sub?.cancel();
      if (mounted) setState(() {});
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
    final cs = Theme.of(context).colorScheme;
    final fg = widget.foreground;
    final live = _live;
    final at = _point ?? LatLng(widget.att.lat, widget.att.lng);
    final until = DateTime.fromMillisecondsSinceEpoch(widget.att.until);
    final hm = '${until.hour.toString().padLeft(2, '0')}:${until.minute.toString().padLeft(2, '0')}';
    const liveInk = Color(0xFF2F7A3B);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: PlaceMap(
              center: at,
              // Пока делится — карта едет за точкой; срок вышел — обычный
              // снимок последней точки.
              follow: live,
              marker: Container(
                key: ValueKey('live-point-${at.latitude},${at.longitude}'),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: live ? liveInk : cs.outline,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 4, 0),
            child: Row(
              children: [
                Icon(live ? Icons.near_me_rounded : Icons.location_off_rounded,
                    size: 18, color: live ? liveInk : fg.withValues(alpha: 0.6)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    live ? trKey('ca.liveUntil').replaceAll('{t}', hm) : trKey('ca.liveEnded'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _title(fg),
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
        ],
      ),
    );
  }
}
