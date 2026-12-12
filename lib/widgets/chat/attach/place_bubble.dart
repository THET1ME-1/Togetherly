import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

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

/// Карта в пузыре: без жестов, в цветах темы, своим слоем перерисовки —
/// при прокрутке ленты она только сдвигается, а не рисуется заново.
class PlaceMap extends StatelessWidget {
  const PlaceMap({super.key, required this.center, this.marker, this.height = 150});

  final LatLng center;
  final Widget? marker;
  final double height;

  /// В тестах вместо карты — заливка: плиткам нужна сеть.
  @visibleForTesting
  static bool debugNoMap = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pin = marker ?? Icon(Icons.location_on_rounded, size: 38, color: cs.primary);
    return SizedBox(
      height: height,
      child: RepaintBoundary(
        child: IgnorePointer(
          child: debugNoMap
              ? Stack(children: [
                  Positioned.fill(child: ColoredBox(color: cs.surfaceContainerHigh)),
                  Center(child: pin),
                ])
              : FlutterMap(
                  key: ValueKey('${center.latitude},${center.longitude}'),
                  options: MapOptions(
                    initialCenter: center,
                    initialZoom: 15,
                    backgroundColor: mapBackground(context.appTheme),
                    interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                  ),
                  children: [
                    ThemedMapLayer(theme: context.appTheme),
                    MarkerLayer(markers: [
                      Marker(point: center, width: 44, height: 44, alignment: Alignment.topCenter, child: pin),
                    ]),
                  ],
                ),
        ),
      ),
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
              marker: Container(
                key: ValueKey('live-point-${at.latitude},${at.longitude}'),
                width: 22,
                height: 22,
                margin: const EdgeInsets.only(top: 11),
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
