import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../dict_strings.dart' show trKey;
import '../../services/chat/nearby_places.dart';
import '../../services/locale_service.dart';
import '../../services/map/map_tiles.dart';
import '../../theme/profile_theme.dart';
import '../../theme/theme_scope.dart';
import '../../widgets/chat/chat_haptics.dart';

/// Что выбрали на экране места.
sealed class PlacePick {
  const PlacePick();
}

/// Точка: с карты или из «Рядом».
class PlacePoint extends PlacePick {
  const PlacePoint({required this.lat, required this.lng, this.title = '', this.addr = ''});
  final double lat;
  final double lng;
  final String title;
  final String addr;
}

/// «Делиться, где я» на срок.
class PlaceLive extends PlacePick {
  const PlaceLive(this.duration);
  final Duration duration;
}

typedef NearbyFn = Future<List<NearbyPlace>> Function(LatLng at);
typedef AddressFn = Future<String> Function(LatLng at);

const kLiveDurations = [Duration(minutes: 15), Duration(hours: 1), Duration(hours: 8)];

/// Место из скрепки — экран 7 макета: карта с булавкой по центру (двигается
/// карта, а не булавка), поиск, «Отправить точку», «Делиться, где я» на
/// 15 минут, час или 8 часов, ниже — «Рядом».
Future<PlacePick?> openChatPlace(
  BuildContext context, {
  LatLng? start,
  List<MemoryPlace> memories = const [],
  NearbyFn? nearby,
  AddressFn? address,
  ColorScheme? scheme,
}) {
  return Navigator.of(context).push<PlacePick>(PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 340),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => ChatPlaceScreen(
        start: start, memories: memories, nearby: nearby, address: address, scheme: scheme),
    transitionsBuilder: (_, anim, _, child) {
      final a = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(a),
          child: child,
        ),
      );
    },
  ));
}

class ChatPlaceScreen extends StatefulWidget {
  const ChatPlaceScreen({super.key, this.start, this.memories = const [], this.nearby, this.address, this.scheme});

  final LatLng? start;
  final List<MemoryPlace> memories;
  final NearbyFn? nearby;
  final AddressFn? address;
  final ColorScheme? scheme;

  /// В тестах вместо карты — заливка: плиткам нужна сеть.
  @visibleForTesting
  static bool debugNoMap = false;

  @override
  State<ChatPlaceScreen> createState() => _ChatPlaceScreenState();
}

class _ChatPlaceScreenState extends State<ChatPlaceScreen> {
  static const _fallback = LatLng(47.0105, 28.8638);
  final _map = MapController();
  final _search = TextEditingController();
  late LatLng _center = widget.start ?? _fallback;
  String _address = '';
  Duration _live = kLiveDurations[1];
  List<NearbyPlace> _nearby = const [];
  List<PlacePoint> _found = const [];
  Timer? _addrDebounce;
  Timer? _searchDebounce;
  LatLng? _nearbyAt;

  @override
  void initState() {
    super.initState();
    _locate();
    _refresh(_center);
  }

  @override
  void dispose() {
    _addrDebounce?.cancel();
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Где человек сейчас: сперва последняя известная точка (мгновенно),
  /// следом точная. Без разрешения карта остаётся на прежнем месте.
  Future<void> _locate({bool tapped = false}) async {
    if (widget.start != null && !tapped) return;
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied && tapped) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && mounted) _moveTo(LatLng(last.latitude, last.longitude));
      final now = await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 8));
      if (mounted) _moveTo(LatLng(now.latitude, now.longitude));
    } catch (_) {}
  }

  void _moveTo(LatLng p) {
    if (!ChatPlaceScreen.debugNoMap) _map.move(p, 16);
    _onCenter(p);
  }

  void _onCenter(LatLng p) {
    _center = p;
    _addrDebounce?.cancel();
    _addrDebounce = Timer(const Duration(milliseconds: 450), () => _refresh(p));
  }

  Future<void> _refresh(LatLng p) async {
    final addr = await (widget.address ?? _reverse)(p);
    if (!mounted || p != _center) return;
    setState(() => _address = addr);
    // «Рядом» не перезапрашиваем на каждый сдвиг: только если ушли дальше 300 м.
    final at = _nearbyAt;
    if (at != null && const Distance().as(LengthUnit.Meter, at, p) < 300) return;
    _nearbyAt = p;
    final osm = await (widget.nearby ?? fetchNearby)(p);
    if (!mounted) return;
    setState(() => _nearby = mergeNearby(memoryPlaces(widget.memories, from: p), osm));
  }

  static String get _lang => LocaleService.instance.language.code;

  static Future<String> _reverse(LatLng p) async {
    try {
      final r = await http.get(
        Uri.https('nominatim.openstreetmap.org', '/reverse', {
          'lat': '${p.latitude}',
          'lon': '${p.longitude}',
          'format': 'json',
          'zoom': '18',
          'addressdetails': '1',
        }),
        headers: {...MapTiles.headers, 'Accept-Language': _lang},
      ).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return '';
      final a = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['address'] as Map? ?? const {};
      final road = a['road'] ?? a['pedestrian'] ?? a['street'] ?? '';
      final house = a['house_number'] ?? '';
      final city = a['city'] ?? a['town'] ?? a['village'] ?? '';
      final street = [road, house].where((s) => '$s'.isNotEmpty).join(', ');
      return street.isNotEmpty ? street : '$city';
    } catch (_) {
      return '';
    }
  }

  void _onSearch(String q) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () async {
      final t = q.trim();
      if (t.length < 3) {
        if (mounted) setState(() => _found = const []);
        return;
      }
      try {
        final r = await http.get(
          Uri.https('nominatim.openstreetmap.org', '/search',
              {'q': t, 'format': 'json', 'limit': '6', 'lat': '${_center.latitude}', 'lon': '${_center.longitude}'}),
          headers: {...MapTiles.headers, 'Accept-Language': _lang},
        ).timeout(const Duration(seconds: 8));
        if (r.statusCode != 200 || !mounted) return;
        final list = jsonDecode(utf8.decode(r.bodyBytes)) as List;
        setState(() => _found = [
              for (final d in list)
                if (d is Map)
                  PlacePoint(
                    lat: double.tryParse('${d['lat']}') ?? 0,
                    lng: double.tryParse('${d['lon']}') ?? 0,
                    title: '${d['display_name']}'.split(',').first.trim(),
                    addr: '${d['display_name']}',
                  ),
            ]);
      } catch (_) {}
    });
  }

  void _pick(PlacePick p) {
    ChatHaptics.send();
    Navigator.of(context).pop(p);
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.scheme ?? Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final mapH = (size.height * 0.45).clamp(220.0, 380.0);
    final text = TextStyle(fontFamily: ProfileTheme.bodyFont, color: cs.onSurface);
    final liveBg = dark ? const Color(0xFF1F3A24) : const Color(0xFFD9F1DD);
    final liveInk = dark ? const Color(0xFF9FDBA9) : const Color(0xFF2F7A3B);

    Widget roundButton(String tip, IconData icon, VoidCallback onTap, {double r = 21}) => Material(
          color: cs.surface,
          borderRadius: BorderRadius.circular(r),
          child: InkWell(
            borderRadius: BorderRadius.circular(r),
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Tooltip(message: tip, child: Icon(icon, color: cs.onSurface)),
            ),
          ),
        );

    return Theme(
      data: Theme.of(context).copyWith(colorScheme: cs),
      child: Scaffold(
        backgroundColor: cs.surface,
        body: Column(
          children: [
            SizedBox(
              height: mapH,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ChatPlaceScreen.debugNoMap
                        ? ColoredBox(color: cs.surfaceContainerHigh)
                        : FlutterMap(
                            mapController: _map,
                            options: MapOptions(
                              initialCenter: _center,
                              initialZoom: widget.start == null ? 13 : 16,
                              backgroundColor: mapBackground(context.appTheme),
                              onPositionChanged: (cam, gesture) {
                                if (gesture) _onCenter(cam.center);
                              },
                            ),
                            children: [ThemedMapLayer(theme: context.appTheme)],
                          ),
                  ),
                  // Булавка стоит, карта едет под ней; остриё — в центре.
                  IgnorePointer(
                    child: Center(
                      child: Transform.translate(
                        offset: const Offset(0, -20),
                        child: Icon(Icons.location_on_rounded, size: 44, color: cs.primary),
                      ),
                    ),
                  ),
                  SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                      child: Row(
                        children: [
                          roundButton(trKey('ca.close'), Icons.close_rounded, () => Navigator.of(context).pop()),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(22)),
                              child: Row(
                                children: [
                                  Icon(Icons.search_rounded, size: 20, color: cs.onSurfaceVariant),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _search,
                                      onChanged: _onSearch,
                                      style: text.copyWith(fontSize: 14.5),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        border: InputBorder.none,
                                        hintText: trKey('ca.placeSearch'),
                                        hintStyle: text.copyWith(fontSize: 14.5, color: cs.onSurfaceVariant),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    right: 14,
                    bottom: 36,
                    child: roundButton(trKey('ca.whereAmI'), Icons.my_location_rounded,
                        () => _locate(tapped: true), r: 16),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Transform.translate(
                offset: const Offset(0, -22),
                child: Container(
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                  ),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 22 + MediaQuery.paddingOf(context).bottom),
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(color: cs.outlineVariant, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_found.isNotEmpty) ...[
                        for (final p in _found)
                          _PlaceRow(
                            icon: Icons.place_rounded,
                            tint: cs.secondaryContainer,
                            ink: cs.onSecondaryContainer,
                            title: p.title,
                            sub: p.addr,
                            scheme: cs,
                            onTap: () {
                              _search.clear();
                              setState(() => _found = const []);
                              FocusScope.of(context).unfocus();
                              _moveTo(LatLng(p.lat, p.lng));
                            },
                          ),
                        const SizedBox(height: 10),
                      ],
                      _BigButton(
                        icon: Icons.pin_drop_rounded,
                        title: trKey('ca.sendPoint'),
                        sub: _address.isEmpty
                            ? trKey('ca.moveMap')
                            : trKey('ca.pointAt').replaceAll('{addr}', _address),
                        background: cs.primary,
                        foreground: cs.onPrimary,
                        onTap: () => _pick(PlacePoint(lat: _center.latitude, lng: _center.longitude, addr: _address)),
                      ),
                      const SizedBox(height: 10),
                      _BigButton(
                        icon: Icons.near_me_rounded,
                        title: trKey('ca.shareLive'),
                        sub: trKey('ca.shareLiveSub'),
                        background: liveBg,
                        foreground: cs.onSurface,
                        iconColor: liveInk,
                        onTap: () => _pick(PlaceLive(_live)),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (final (i, d) in kLiveDurations.indexed) ...[
                            if (i > 0) const SizedBox(width: 8),
                            Expanded(
                              child: _Chip(
                                label: liveDurationLabel(d),
                                on: d == _live,
                                onColor: liveInk,
                                offColor: cs.surfaceContainerHigh,
                                scheme: cs,
                                onTap: () {
                                  ChatHaptics.tap();
                                  setState(() => _live = d);
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (_nearby.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          trKey('ca.nearby').toUpperCase(),
                          style: text.copyWith(
                              fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: 0.5, color: cs.onSurfaceVariant),
                        ),
                        const SizedBox(height: 4),
                        for (final p in _nearby)
                          _PlaceRow(
                            icon: _iconOf(p.kind),
                            tint: _tintOf(p.kind, dark),
                            ink: _inkOf(p.kind, dark),
                            title: p.name,
                            sub: distanceLabel(p.meters, _lang),
                            scheme: cs,
                            onTap: () => _pick(PlacePoint(lat: p.point.latitude, lng: p.point.longitude, title: p.name)),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _iconOf(NearbyKind k) => switch (k) {
        NearbyKind.ours => Icons.favorite_rounded,
        NearbyKind.cafe => Icons.local_cafe_rounded,
        NearbyKind.food => Icons.restaurant_rounded,
        NearbyKind.bar => Icons.local_bar_rounded,
        NearbyKind.park => Icons.park_rounded,
        NearbyKind.fun => Icons.theaters_rounded,
      };

  static double _hueOf(NearbyKind k) => switch (k) {
        NearbyKind.ours => 270,
        NearbyKind.cafe => 35,
        NearbyKind.food => 15,
        NearbyKind.bar => 330,
        NearbyKind.park => 130,
        NearbyKind.fun => 210,
      };

  static Color _tintOf(NearbyKind k, bool dark) =>
      HSLColor.fromAHSL(1, _hueOf(k), dark ? 0.3 : 0.75, dark ? 0.24 : 0.88).toColor();
  static Color _inkOf(NearbyKind k, bool dark) =>
      HSLColor.fromAHSL(1, _hueOf(k), dark ? 0.55 : 0.55, dark ? 0.78 : 0.32).toColor();
}

/// «15 мин», «1 час», «8 часов».
String liveDurationLabel(Duration d) => switch (d.inMinutes) {
      15 => trKey('ca.live15'),
      60 => trKey('ca.live1h'),
      _ => trKey('ca.live8h'),
    };

class _BigButton extends StatelessWidget {
  const _BigButton({
    required this.icon,
    required this.title,
    required this.sub,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String title;
  final String sub;
  final Color background;
  final Color foreground;
  final Color? iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: background,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Icon(icon, size: 26, color: iconColor ?? foreground),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontFamily: ProfileTheme.bodyFont,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: foreground)),
                      Text(sub,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: ProfileTheme.bodyFont,
                              fontSize: 12.5,
                              color: foreground.withValues(alpha: 0.85))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.on,
    required this.onColor,
    required this.offColor,
    required this.scheme,
    required this.onTap,
  });

  final String label;
  final bool on;
  final Color onColor;
  final Color offColor;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(color: on ? onColor : offColor, borderRadius: BorderRadius.circular(999)),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label,
                  style: TextStyle(
                      fontFamily: ProfileTheme.bodyFont,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: on ? Colors.white : scheme.onSurface)),
            ),
          ),
        ),
      );
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.icon,
    required this.tint,
    required this.ink,
    required this.title,
    required this.sub,
    required this.scheme,
    required this.onTap,
  });

  final IconData icon;
  final Color tint;
  final Color ink;
  final String title;
  final String sub;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 20, color: ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontFamily: ProfileTheme.bodyFont,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface)),
                    if (sub.isNotEmpty)
                      Text(sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: ProfileTheme.bodyFont, fontSize: 12.5, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}
