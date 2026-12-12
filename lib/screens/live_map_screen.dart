import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_new_shapes/material_new_shapes.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../dict_strings.dart' show trKey;
import '../l10n/where_places_text.dart';
import '../models/geo_arc.dart';
import '../models/globe_math.dart';
import '../models/live_point_age.dart';
import '../models/memory.dart';
import '../models/pair_places.dart';
import '../services/live_ask_service.dart';
import '../services/live_location_service.dart';
import '../services/map/country_shapes.dart';
import '../services/memory_repository.dart';
import '../services/locale_service.dart';
import '../services/map/directions.dart';
import '../services/map/map_palette.dart';
import '../services/map/map_tiles.dart';
import '../services/map/my_position_feed.dart';
import '../services/miss_you_repository.dart';
import '../services/pocketbase_service.dart';
import '../theme/app_theme.dart';
import '../theme/fonts.dart';
import '../theme/profile_theme.dart';
import '../widgets/connect_expressive.dart';
import '../widgets/map/globe_view.dart';
import '../widgets/map/land_shapes.dart';
import '../widgets/map/map_arc_layer.dart';
import '../widgets/map/map_balloon.dart';
import '../widgets/map/place_marker.dart';

/// Дальше этого экран открывается глобусом: на плоской карте двое из разных
/// стран видят поле между собой и ни одной своей улицы.
const double kGlobeStartMeters = 1000 * 1000;

/// Доли перехода «глобус → карта»: приближение, развёртка, детали.
const double _t1 = .55, _t2 = .85;
const Duration _transitionTime = Duration(milliseconds: 1400);

/// Карта «Где мы»: глобус для дальнего плана, векторная карта в цветах темы
/// вблизи, дуга из точек между двумя людьми и «Скучаю» по ней.
///
/// Глобус и развёртку рисует свой painter (`GlobePainter`), плоскую карту —
/// flutter_map с `ThemedMapLayer`. Переход между ними — в
/// `GlobeTransition`: шар приезжает к камере карты, раскатывается в её
/// проекцию, и только тогда поверх проявляются тайлы.
class LiveMapScreen extends StatefulWidget {
  final String pairId;
  final String partnerUid;
  final String partnerName;
  final String partnerAvatarUrl;
  final String myAvatarUrl;
  final AppTheme theme;

  /// Стартовый центр (обычно «обе точки» из превью), чтобы перелёт читался.
  final LatLng? initialCenter;
  final double initialZoom;

  /// Воспоминания для меток мест. null — экран сам берёт ленту пары из
  /// кэша ([MemoryRepository.watch]); лента передаёт свой список, где
  /// секретные открыты замком ([secretUnlocked]).
  final List<Memory>? memories;
  final bool secretUnlocked;

  /// «Открыть воспоминание» в карточке места; null — кнопки нет.
  final ValueChanged<Memory>? onOpenMemory;

  const LiveMapScreen({
    super.key,
    required this.pairId,
    required this.partnerUid,
    required this.partnerName,
    required this.partnerAvatarUrl,
    required this.myAvatarUrl,
    required this.theme,
    this.initialCenter,
    this.initialZoom = 13,
    this.memories,
    this.secretUnlocked = false,
    this.onOpenMemory,
  });

  @override
  State<LiveMapScreen> createState() => _LiveMapScreenState();
}

class _LiveMapScreenState extends State<LiveMapScreen> with TickerProviderStateMixin {
  final MapController _map = MapController();

  StreamSubscription<LivePoint?>? _partnerSub;
  MyPositionFeed? _meFeed;
  LatLng? _me;
  LivePoint? _partner;
  bool _mapReady = false;
  bool _decided = false;
  Timer? _decideTimer;

  /// 0 — глобус, 1 — карта; между ними идёт переход.
  late final AnimationController _mode =
      AnimationController(vsync: this, value: 1, duration: _transitionTime);
  late final Animation<double> _tiles = _mode.drive(CurveTween(curve: const Interval(_t2, 1)));
  late final AnimationController _fly =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
  final ValueNotifier<double?> _flyValue = ValueNotifier(null);
  late final AnimationController _bump =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final Animation<double> _bumpScale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.14).chain(CurveTween(curve: Curves.easeOut)), weight: 40),
    TweenSequenceItem(tween: Tween(begin: 1.14, end: 1.0).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 60),
  ]).animate(_bump);

  GlobeTransition? _transition;

  /// Поворот шара пальцем, градусы (долгота, широта). Уведомителем: кадр
  /// поворота перерисовывает шар и метки, а не весь экран с панелью.
  final ValueNotifier<Offset> _drag = ValueNotifier(Offset.zero);
  bool _scaledToMap = false;
  double? _fitZoom;

  // ── Места воспоминаний ──────────────────────────────────────────────────
  StreamSubscription<List<Memory>>? _memSub;
  List<Memory> _places = const [];
  CountryShapes? _countries;
  PlacesSummary _summary = PlacesSummary.empty;

  /// Карточки ленты мест: стопки по 25 км.
  List<PlaceCluster> _strip = const [];

  /// Выбранное место — панель показывает его карточку.
  PlaceCluster? _selected;

  /// Зум карты для стопок меток; пересчёт — когда он сдвинулся на четверть.
  double _markerZoom = 13;

  /// Стопки меток на шаре под радиус (ключ — радиус, округлённый по шагам).
  ({int bucket, List<PlaceCluster> clusters})? _globeClusters;

  List<LandRing>? _land110, _land50;
  RoundedPolygon _partnerShape = kAvatarShapes.first;
  RoundedPolygon _myShape = kAvatarShapes[4];

  String? _toast;
  Timer? _toastTimer;

  // Раскладка экрана, пересчитывается в build.
  Size _size = Size.zero;
  double _topBar = 0, _panelTop = 0;
  double _panelHeight = 200;
  Offset _focus = Offset.zero;

  bool get _inMap => _mode.value >= 1 && !_mode.isAnimating;

  /// Оба на карте — есть дуга, «Скучаю» и маршрут к партнёру.
  bool get _paired => _me != null && _partner != null;

  /// Есть что показать: я, партнёр или места. Экран и глобус работают и
  /// без точки партнёра (раньше ждали её на весь экран).
  bool get _hasAnything => _me != null || _partner != null || _places.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _partnerSub = LiveLocationService.instance.watchPartner(widget.pairId, widget.partnerUid).listen(_onPartner);
    _startMyStream();
    _loadShapes();
    LandShapes.coarse().then((v) => mounted ? setState(() => _land110 = v) : null);
    LandShapes.detailed().then((v) => mounted ? setState(() => _land50 = v) : null);
    _fly.addListener(() => _flyValue.value = _fly.isAnimating ? _fly.value : null);
    _fly.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        _flyValue.value = null;
        _bump.forward(from: 0);
      }
    });
    _mode.addStatusListener((s) {
      if (s == AnimationStatus.completed || s == AnimationStatus.dismissed) {
        if (mounted) setState(() {});
      }
    });
    // Без второй точки дольше четырёх секунд — открываемся тем, что есть.
    // Тогда же «Ждём геопозицию» сменяется строкой «не делится местом».
    _decideTimer = Timer(const Duration(seconds: 4), () {
      _decide(force: true);
      if (mounted) setState(() => _waited = true);
    });
    _startPlaces();
  }

  void _startPlaces() {
    CountryShapes.load().then((c) {
      if (!mounted) return;
      _countries = c;
      _setPlaces(_places);
    }).catchError((Object e) => debugPrint('LiveMap countries: $e'));
    final given = widget.memories;
    if (given != null) {
      _setPlaces(mappableMemories(given, secretUnlocked: widget.secretUnlocked));
      return;
    }
    if (widget.pairId.isEmpty) return;
    _memSub = MemoryRepository.instance.watch(widget.pairId).listen(
          (all) => _setPlaces(mappableMemories(all)),
          onError: (Object e) => debugPrint('LiveMap memories: $e'),
        );
  }

  void _setPlaces(List<Memory> places) {
    if (!mounted) return;
    final c = _countries;
    setState(() {
      _places = places;
      _globeClusters = null;
      _summary = summarizePlaces(places, countryOf: (lat, lng) => c?.countryOf(lat, lng));
      _strip = _stripOf(places);
      final sel = _selected;
      if (sel != null && !places.any((m) => m.id == sel.memories.first.id)) _selected = null;
    });
    _decide();
  }

  /// Лента мест: рядом со мной первой, дальше — где больше воспоминаний.
  List<PlaceCluster> _stripOf(List<Memory> places) {
    final list = clusterPlaces(places, meters: 25000);
    final me = _me;
    double near(PlaceCluster c) => me == null ? 0 : (c.metersFrom(me) < 25000 ? -1 : 0);
    list.sort((a, b) {
      final n = near(a).compareTo(near(b));
      if (n != 0) return n;
      final k = b.count.compareTo(a.count);
      if (k != 0) return k;
      return b.memories.first.createdAt.compareTo(a.memories.first.createdAt);
    });
    return list;
  }

  @override
  void dispose() {
    _partnerSub?.cancel();
    _memSub?.cancel();
    _meFeed?.dispose();
    _decideTimer?.cancel();
    _toastTimer?.cancel();
    _drag.dispose();
    _mode.dispose();
    _fly.dispose();
    _bump.dispose();
    _flyValue.dispose();
    super.dispose();
  }

  Future<void> _loadShapes() async {
    final prefs = await SharedPreferences.getInstance();
    RoundedPolygon shapeFor(String uid) {
      final i = prefs.getInt('avatar_shape_$uid') ?? defaultShapeIndexForUid(uid);
      return kAvatarShapes[i.clamp(0, kAvatarShapes.length - 1)];
    }

    if (!mounted) return;
    setState(() {
      _partnerShape = shapeFor(widget.partnerUid);
      _myShape = shapeFor(PocketBaseService().userId ?? '');
    });
  }

  /// Своя точка. Пока показ включён, она приходит от службы показа, а своей
  /// подписки на общий поток геопозиции у экрана нет (обращение 383).
  void _startMyStream() {
    final live = LiveLocationService.instance;
    final feed = MyPositionFeed(
      onPosition: (pos) => _onMe(LatLng(pos.latitude, pos.longitude)),
      sharedFix: live.isSharing ? live.myFix : null,
    );
    _meFeed = feed;
    unawaited(feed.start());
  }

  void _onMe(LatLng p) {
    if (!mounted) return;
    final first = _me == null;
    setState(() {
      _me = p;
      // «Рядом с тобой» встаёт первой, как только стала известна своя точка.
      if (first) _strip = _stripOf(_places);
    });
    _decide();
  }

  /// Всё, что стоит на карте: я, партнёр, центры мест.
  List<LatLng> _allPoints() => [
        ?_me,
        ?_partner?.latLng,
        for (final c in _strip) c.center,
      ];

  void _onPartner(LivePoint? p) {
    if (!mounted) return;
    setState(() => _partner = p);
    _decide();
  }

  /// Четыре секунды ожидания второй точки прошли.
  bool _waited = false;

  /// С чего начать: далеко — глобус, близко — карта. Оба на карте — решает
  /// расстояние между ними; иначе — разброс всего, что есть (я, партнёр,
  /// места): места в разных странах открывают глобус.
  void _decide({bool force = false}) {
    if (_decided) return;
    if (force) _waited = true;
    final me = _me, partner = _partner?.latLng;
    if (!_waited && (me == null || partner == null)) return;
    if (!_hasAnything) return;
    _decided = true;
    _decideTimer?.cancel();
    final spread = me != null && partner != null
        ? LiveLocationService.distanceMeters(me, partner)
        : _spreadOf(_allPoints());
    if (spread > kGlobeStartMeters) {
      _mode.value = 0;
      setState(() {});
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitBoth(animate: false));
    }
  }

  static double _spreadOf(List<LatLng> pts) {
    var best = 0.0;
    for (var i = 0; i < pts.length; i++) {
      for (var j = i + 1; j < pts.length; j++) {
        best = math.max(best, LiveLocationService.distanceMeters(pts[i], pts[j]));
      }
    }
    return best;
  }

  // ── Камера карты ────────────────────────────────────────────────────────

  EdgeInsets get _fitPadding => EdgeInsets.fromLTRB(72, _topBar + 100, 72, _size.height - _panelTop + 36);

  /// Кадр карты: люди, если они есть; без людей — места.
  MapCamera? _fitCamera([List<LatLng>? only]) {
    if (!_mapReady) return null;
    var coords = only ?? [?_me, ?_partner?.latLng];
    if (coords.isEmpty) coords = [for (final c in _strip) c.center];
    if (coords.isEmpty) return null;
    try {
      return CameraFit.coordinates(coordinates: coords, padding: _fitPadding, maxZoom: 16).fit(_map.camera);
    } catch (_) {
      return null;
    }
  }

  void _fitBoth({bool animate = true}) {
    final fit = _fitCamera();
    if (fit == null) return;
    _fitZoom = fit.zoom;
    try {
      _map.move(fit.center, fit.zoom);
    } catch (_) {}
  }

  void _centerOnMe() {
    final me = _me;
    if (me == null || !_mapReady) return;
    try {
      _map.move(me, math.max(_map.camera.zoom, 15));
    } catch (_) {}
  }

  void _onMapMoved(MapCamera camera, bool hasGesture) {
    // Стопки меток пересобираются, когда зум сдвинулся на четверть шага, а не
    // на каждом кадре движения.
    if ((camera.zoom - _markerZoom).abs() >= .25 && _places.isNotEmpty) {
      setState(() => _markerZoom = camera.zoom);
    }
    if (!hasGesture || !_inMap || !_hasAnything) return;
    final threshold = math.min(3.0, (_fitZoom ?? 6) - 1.5);
    if (camera.zoom < threshold) _goGlobe();
  }

  // ── Переходы ────────────────────────────────────────────────────────────

  double get _gap => math.max(60, _focus.dy - (_topBar + 20));

  /// Шар в покое. Оба на карте — посередине дуги, размер по расстоянию между
  /// ними. Иначе — посередине всего, что есть (я, партнёр, места), размер
  /// по разбросу: самая дальняя точка от середины — как половина дуги.
  GlobeView _restView() {
    final me = _me, partner = _partner?.latLng;
    final LatLng mid;
    final double ang;
    if (me != null && partner != null) {
      mid = greatCircle(me, partner, segments: 2)[1];
      ang = LiveLocationService.distanceMeters(me, partner) / 6371008.8;
    } else {
      final pts = _allPoints();
      var x = 0.0, y = 0.0, z = 0.0;
      for (final p in pts) {
        final v = Vec3.fromLatLng(p.latitude, p.longitude);
        x += v.x;
        y += v.y;
        z += v.z;
      }
      final n = math.sqrt(x * x + y * y + z * z);
      mid = n < 1e-9
          ? (pts.isEmpty ? const LatLng(47.0105, 28.8638) : pts.first)
          : LatLng(math.asin(z / n) * 180 / math.pi, math.atan2(y, x) * 180 / math.pi);
      var far = 0.0;
      for (final p in pts) {
        far = math.max(far, LiveLocationService.distanceMeters(mid, p));
      }
      ang = 2 * far / 6371008.8;
    }
    final w = _size.width;
    final r = (.42 * w / math.max(ang, 1e-4)).clamp(.42 * w, 1.45 * w).toDouble();
    final drag = _drag.value;
    return GlobeView(
      lat: (mid.latitude + drag.dy).clamp(-80.0, 80.0).toDouble(),
      lon: mid.longitude + drag.dx,
      radius: r,
    );
  }

  GlobeTransition _transitionFor(MapCamera cam, GlobeView rest) {
    final c = cam.screenOffsetToLatLng(_focus);
    return GlobeTransition(
      rest: rest,
      target: GlobeTarget(
        lat: c.latitude,
        lon: c.longitude,
        radius: matchRadius(zoom: cam.zoom, lat: c.latitude),
      ),
      focus: _focus,
      horizonGap: _gap,
      camera: MercatorCamera(
        centerLat: cam.center.latitude,
        centerLon: cam.center.longitude,
        zoom: cam.zoom,
        size: cam.size,
      ),
    );
  }

  Duration _timeFor(double distance) => _transitionTime * distance.abs().clamp(.2, 1.0);

  /// С шара на карту. [only] — в кадр только эти точки (касание места).
  Future<void> _goMap([List<LatLng>? only]) async {
    if (_mode.isAnimating || _mode.value >= 1 || !_hasAnything) return;
    final fit = _fitCamera(only);
    if (fit == null) return;
    _fitZoom = fit.zoom;
    try {
      _map.move(fit.center, fit.zoom);
    } catch (_) {}
    _transition = _transitionFor(fit, _restView());
    HapticFeedback.selectionClick();
    await _mode.animateTo(1, duration: _timeFor(1 - _mode.value), curve: Curves.linear);
  }

  void _goGlobe() {
    if (_mode.isAnimating || _mode.value <= 0 || !_hasAnything || !_mapReady) return;
    _drag.value = Offset.zero;
    _transition = _transitionFor(_map.camera, _restView());
    HapticFeedback.selectionClick();
    setState(() {});
    _mode.animateBack(0, duration: _timeFor(_mode.value), curve: Curves.linear);
  }

  /// Как точка сферы попадает на экран в этот кадр.
  GlobeScene? _scene() {
    if (!_hasAnything || _size.isEmpty) return null;
    final p = _mode.value;
    if (p <= 0 && !_mode.isAnimating) {
      final rest = _restView();
      return GlobeScene.globe(GlobeTransition(
        rest: rest,
        target: GlobeTarget(lat: rest.lat, lon: rest.lon, radius: rest.radius),
        focus: _focus,
        horizonGap: _gap,
        camera: MercatorCamera(centerLat: rest.lat, centerLon: rest.lon, zoom: 0, size: _size),
      ).viewAt(0));
    }
    final t = _transition;
    if (t == null) return null;
    if (p <= _t1) return GlobeScene.globe(t.viewAt(p / _t1));
    final a = Curves.easeInOutCubic.transform(((p - _t1) / (_t2 - _t1)).clamp(0.0, 1.0));
    return GlobeScene.unroll(t, a, landMix: ((p - _t2) / (1 - _t2)).clamp(0.0, 1.0));
  }

  // ── «Скучаю» и «Как доехать» ────────────────────────────────────────────

  Future<void> _sendMissYou() async {
    final s = LocaleService.current;
    HapticFeedback.lightImpact();
    if (!(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _fly.forward(from: 0);
    } else {
      _bump.forward(from: 0);
    }
    _showToast(s.liveMapMissYouSent);
    final ok = await MissYouRepository().sendMissYou(widget.pairId);
    if (!ok && mounted) _showToast(s.giftFailed);
  }

  void _openRoute() {
    final p = _partner;
    if (p == null) return;
    openDirections(context, p.latLng, widget.partnerName);
  }

  void _showToast(String text) {
    _toastTimer?.cancel();
    setState(() => _toast = text);
    _toastTimer = Timer(const Duration(milliseconds: 1900), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  // ── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final cs = ProfileTheme.schemeFor(widget.theme);
    final palette = MapTiles.paletteOf(widget.theme);
    final media = MediaQuery.of(context);
    return Theme(
      data: ProfileTheme.data(cs),
      child: Scaffold(
        backgroundColor: cs.surface,
        body: LayoutBuilder(builder: (context, box) {
          _size = box.biggest;
          _topBar = media.padding.top + 12 + 48;
          _panelTop = box.maxHeight - _panelHeight;
          _focus = Offset(box.maxWidth / 2, (_topBar + _panelTop) / 2);
          return Stack(
            children: [
              Positioned.fill(child: _globeLayer(palette)),
              Positioned.fill(child: _mapLayer(palette, cs)),
              Positioned.fill(child: _overlayPlaces()),
              Positioned.fill(child: _overlayBalloons(cs, palette)),
              _topControls(cs),
              _sideButtons(cs),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _MeasureSize(
                  onChange: (s) {
                    if ((s.height - _panelHeight).abs() > .5) setState(() => _panelHeight = s.height);
                  },
                  child: _panel(cs, media.padding.bottom),
                ),
              ),
              _toastView(cs),
            ],
          );
        }),
      ),
    );
  }

  Widget _globeLayer(MapPalette palette) {
    return AnimatedBuilder(
      animation: Listenable.merge([_mode, _flyValue, _drag]),
      builder: (context, _) {
        if (_inMap) return const SizedBox.shrink();
        final scene = _scene();
        if (scene == null) return const SizedBox.shrink();
        final land = scene.radius > 700 ? (_land50 ?? _land110) : (_land110 ?? _land50);
        final arc = _paired ? scene.arc(greatCircle(_me!, _partner!.latLng, segments: 64)) : const <Offset>[];
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: _goMap,
          onScaleStart: (_) => _scaledToMap = false,
          onScaleUpdate: (d) {
            if (_mode.isAnimating || _mode.value > 0) return;
            if (d.pointerCount >= 2) {
              if (d.scale > 1.18 && !_scaledToMap) {
                _scaledToMap = true;
                _goMap();
              }
              return;
            }
            final r = _restView().radius;
            _drag.value += Offset(
              -d.focalPointDelta.dx / r * 180 / math.pi,
              d.focalPointDelta.dy / r * 180 / math.pi,
            );
          },
          child: CustomPaint(
            size: Size.infinite,
            painter: GlobePainter(
              scene: scene,
              land: land ?? const [],
              palette: palette,
              arc: arc,
              fly: _flyValue.value,
            ),
          ),
        );
      },
    );
  }

  Widget _mapLayer(MapPalette palette, ColorScheme cs) {
    final me = _me, partner = _partner;
    final center = widget.initialCenter ?? partner?.latLng ?? me ?? const LatLng(47.0105, 28.8638);
    return IgnorePointer(
      ignoring: !_inMap,
      child: FadeTransition(
        opacity: _tiles,
        child: FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: center,
            initialZoom: widget.initialZoom,
            minZoom: 1.5,
            maxZoom: 18,
            backgroundColor: palette.land,
            // Поворот выключен: двумя пальцами карту переворачивали вверх
            // ногами, а вернуть север было нечем.
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onMapReady: () {
              _mapReady = true;
              if (_decided && _mode.value >= 1) _fitBoth(animate: false);
            },
            onPositionChanged: _onMapMoved,
          ),
          children: [
            ThemedMapLayer(theme: widget.theme),
            if (_inMap && _places.isNotEmpty)
              MarkerLayer(
                markers: [
                  for (final c in _mapClusters())
                    Marker(
                      key: ValueKey('place-${c.key}'),
                      point: c.center,
                      width: kPlaceMarkerSize + 26,
                      height: kPlaceMarkerSize + 26,
                      child: Center(child: _placeMarker(c)),
                    ),
                ],
              ),
            if (_inMap && me != null && partner != null)
              MapArcLayer(from: me, to: partner.latLng, palette: palette, fly: _flyValue),
            if (_inMap)
              MarkerLayer(
                markers: [
                  if (me != null)
                    Marker(
                      point: me,
                      width: kBalloonWidth,
                      height: kBalloonHeight,
                      alignment: kBalloonAlignment,
                      child: _myBalloon(cs, palette),
                    ),
                  if (partner != null)
                    Marker(
                      point: partner.latLng,
                      width: kBalloonWidth,
                      height: kBalloonHeight,
                      alignment: kBalloonAlignment,
                      child: _partnerBalloon(cs, palette),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  // ── Метки мест ──────────────────────────────────────────────────────────

  /// Меньше этого между центрами меток — одна стопка.
  static const double _clusterPx = 52;

  /// Стопки меток на карте под текущий зум.
  List<PlaceCluster> _mapClusters() {
    final lat = _me?.latitude ?? (_strip.isEmpty ? 45.0 : _strip.first.center.latitude);
    return clusterPlaces(_places, meters: mapMetersPerPx(_markerZoom, lat) * _clusterPx);
  }

  /// Стопки меток на шаре: пересобираются, когда радиус сдвинулся на 15%, а
  /// не на каждом кадре поворота или перехода.
  List<PlaceCluster> _globeClustersFor(double radius) {
    final bucket = (math.log(radius) / math.log(1.15)).round();
    final cached = _globeClusters;
    if (cached != null && cached.bucket == bucket) return cached.clusters;
    final clusters = clusterPlaces(_places, meters: globeMetersPerPx(radius) * _clusterPx);
    _globeClusters = (bucket: bucket, clusters: clusters);
    return clusters;
  }

  Widget _placeMarker(PlaceCluster c) => PlaceMarker(
        cluster: c,
        selected: _selected?.key == c.key,
        onTap: () => _onPlaceTap(c),
      );

  /// Касание метки. Стопка, которая раскладывается при приближении, —
  /// приближаем к ней; одно место (или всё в одной точке) — карточка.
  void _onPlaceTap(PlaceCluster c) {
    HapticFeedback.selectionClick();
    final pts = [for (final m in c.memories) LatLng(m.latitude!, m.longitude!)];
    final splits = c.count > 1 && _spreadOf(pts) > kSamePlaceMeters;
    if (!_inMap) {
      setState(() => _selected = splits ? null : c);
      unawaited(_goMap(pts));
      return;
    }
    if (splits) {
      final fit = _fitCamera(pts);
      if (fit != null) {
        try {
          _map.move(fit.center, math.max(fit.zoom, _map.camera.zoom + 1));
        } catch (_) {}
      }
      return;
    }
    setState(() => _selected = c);
    try {
      _map.move(c.center, math.max(_map.camera.zoom, 14));
    } catch (_) {}
  }

  /// Касание карточки ленты: место крупно и его карточка.
  void _onStripTap(PlaceCluster c) {
    HapticFeedback.selectionClick();
    setState(() => _selected = c);
    final pts = [for (final m in c.memories) LatLng(m.latitude!, m.longitude!)];
    if (!_inMap) {
      unawaited(_goMap(pts));
      return;
    }
    final fit = _fitCamera(pts);
    if (fit == null) return;
    try {
      _map.move(fit.center, fit.zoom);
    } catch (_) {}
  }

  /// Метки поверх шара и развёртки: там карты ещё нет. Обратная сторона
  /// шара меток не показывает.
  Widget _overlayPlaces() {
    if (_places.isEmpty) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: Listenable.merge([_mode, _drag]),
      builder: (context, _) {
        if (_inMap) return const SizedBox.shrink();
        final scene = _scene();
        if (scene == null) return const SizedBox.shrink();
        const half = (kPlaceMarkerSize + 26) / 2;
        return Stack(
          children: [
            for (final c in _globeClustersFor(scene.radius))
              if (scene.toScreen(c.center) case final at?)
                Positioned(
                  key: ValueKey('place-${c.key}'),
                  left: at.dx - half,
                  top: at.dy - half,
                  width: half * 2,
                  height: half * 2,
                  child: Center(child: _placeMarker(c)),
                ),
          ],
        );
      },
    );
  }

  /// Шарики поверх глобуса и развёртки — там, где карта ещё не видна.
  Widget _overlayBalloons(ColorScheme cs, MapPalette palette) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: Listenable.merge([_mode, _drag]),
        builder: (context, _) {
          if (_inMap) return const SizedBox.shrink();
          final scene = _scene();
          if (scene == null) return const SizedBox.shrink();
          final me = _me, partner = _partner?.latLng;
          final m = me == null ? null : scene.toScreen(me);
          final p = partner == null ? null : scene.toScreen(partner);
          return Stack(
            children: [
              if (m != null)
                Positioned(
                  left: m.dx - kBalloonWidth / 2,
                  top: m.dy - kBalloonDotY,
                  child: _myBalloon(cs, palette),
                ),
              if (p != null)
                Positioned(
                  left: p.dx - kBalloonWidth / 2,
                  top: p.dy - kBalloonDotY,
                  child: _partnerBalloon(cs, palette),
                ),
            ],
          );
        },
      ),
    );
  }

  BalloonColors _colors(ColorScheme cs, MapPalette palette, {required bool partner}) => BalloonColors(
        ring: cs.surface,
        string: cs.onSecondaryContainer,
        dot: palette.thread,
        face: partner ? cs.secondaryContainer : cs.tertiaryContainer,
        onFace: partner ? cs.onSecondaryContainer : cs.onTertiaryContainer,
      );

  Widget _myBalloon(ColorScheme cs, MapPalette palette) => MapBalloon(
        key: const ValueKey('me'),
        shape: _myShape,
        avatarUrl: widget.myAvatarUrl,
        name: LocaleService.current.liveMapYou,
        colors: _colors(cs, palette, partner: false),
        live: true,
      );

  Widget _partnerBalloon(ColorScheme cs, MapPalette palette) {
    final p = _partner;
    final stale = p != null && _isStale(p.updatedAt);
    return ScaleTransition(
      scale: _bumpScale,
      alignment: const Alignment(0, .85),
      child: MapBalloon(
        key: const ValueKey('partner'),
        shape: _partnerShape,
        avatarUrl: widget.partnerAvatarUrl,
        name: widget.partnerName,
        colors: _colors(cs, palette, partner: true),
        live: true,
        stale: stale,
      ),
    );
  }

  Widget _topControls(ColorScheme cs) {
    final s = LocaleService.current;
    return Positioned(
      top: MediaQuery.of(context).padding.top + 12,
      left: 16,
      right: 16,
      child: Row(
        children: [
          _RoundButton(
            icon: Icons.arrow_back_rounded,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onTap: () => Navigator.pop(context),
            cs: cs,
          ),
          const Spacer(),
          // На узком экране с крупным шрифтом переключатель ужимается, а не
          // вылезает за край.
          if (_hasAnything)
            Flexible(
              flex: 6,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedBuilder(
                  animation: _mode,
                  builder: (context, _) => _ModeSwitch(
                    cs: cs,
                    globe: _mode.value < .5,
                    globeLabel: s.liveMapGlobe,
                    mapLabel: s.liveMapMapMode,
                    onGlobe: _goGlobe,
                    onMap: _goMap,
                  ),
                ),
              ),
            ),
          const Spacer(),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _sideButtons(ColorScheme cs) {
    final s = LocaleService.current;
    return Positioned(
      right: 16,
      top: _topBar + 16,
      child: AnimatedBuilder(
        animation: _mode,
        builder: (context, _) {
          final globe = _mode.value < .5 && _hasAnything;
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: globe
                ? _RoundButton(
                    key: const ValueKey('zoom'),
                    icon: Icons.zoom_in_map_rounded,
                    tooltip: s.liveMapZoomIn,
                    onTap: _goMap,
                    cs: cs,
                    squircle: true,
                  )
                : Column(
                    key: const ValueKey('map'),
                    children: [
                      if (_paired)
                        _RoundButton(
                          icon: Icons.group_rounded,
                          tooltip: s.liveMapShowBoth,
                          onTap: _fitBoth,
                          cs: cs,
                          squircle: true,
                        ),
                      if (_paired && _me != null) const SizedBox(height: 8),
                      if (_me != null)
                        _RoundButton(
                          icon: Icons.my_location_rounded,
                          tooltip: s.liveMapCenterMe,
                          onTap: _centerOnMe,
                          cs: cs,
                          squircle: true,
                        ),
                    ],
                  ),
          );
        },
      ),
    );
  }

  /// Панель снизу (макет «Б»): сверху мы — партнёр с расстоянием и «Скучаю»
  /// или строка «не делится местом» с «Попросить»; ниже «Наши места» и лента.
  /// Выбрано место — вместо этого его карточка.
  Widget _panel(ColorScheme cs, double bottomInset) {
    final sel = _selected;
    final calm = MediaQuery.disableAnimationsOf(context);
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      ),
      padding: EdgeInsets.fromLTRB(20, 20, 20, 16 + bottomInset),
      child: AnimatedSize(
        duration: Duration(milliseconds: calm ? 0 : 280),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: Duration(milliseconds: calm ? 0 : 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: sel != null
              ? KeyedSubtree(
                  key: ValueKey('card-${sel.key}'),
                  child: PlaceCard(
                    cluster: sel,
                    me: _me,
                    onOpen: widget.onOpenMemory,
                    onRoute: (m) => openDirections(
                      context,
                      LatLng(m.latitude!, m.longitude!),
                      m.locationName?.trim().isNotEmpty == true ? m.locationName! : (m.title ?? ''),
                    ),
                    onClose: () {
                      HapticFeedback.selectionClick();
                      setState(() => _selected = null);
                    },
                  ),
                )
              : Column(
                  key: const ValueKey('panel-main'),
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _peopleBlock(cs),
                    if (_strip.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      _placesBlock(cs),
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  /// Мы сейчас: ждём первые секунды, потом — партнёр на карте или строка
  /// «не делится местом».
  Widget _peopleBlock(ColorScheme cs) {
    final s = LocaleService.current;
    final me = _me, partner = _partner;
    final fill = widget.theme.fillColor;
    final onFill = AppThemes.onColor(fill, mode: widget.theme.brightness);
    if (partner == null && _waited) return _notSharingRow(cs);
    return partner == null
          ? Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    s.liveMapWaitingPartner,
                    style: AppFonts.onest(size: 15, weight: 500, color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          me == null
                              ? '—'
                              : LiveLocationService.formatDistance(
                                  LiveLocationService.distanceMeters(me, partner.latLng)),
                          style: AppFonts.unbounded(size: 40, weight: 800, color: cs.onSurface, height: 1),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Tooltip(
                      message: s.missYouTitle,
                      child: Material(
                        color: fill,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: _sendMissYou,
                          child: SizedBox(
                            width: 56,
                            height: 56,
                            child: Icon(Icons.favorite_rounded, color: onFill, size: 26),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    AvatarFace(
                      shape: _partnerShape,
                      size: 30,
                      avatarUrl: widget.partnerAvatarUrl,
                      name: widget.partnerName,
                      fill: cs.secondaryContainer,
                      onFill: cs.onSecondaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(
                            text: widget.partnerName,
                            style: AppFonts.onest(size: 15, weight: 700, color: cs.onSurface),
                          ),
                          if (_ageCaption(partner) != null)
                            TextSpan(
                              text: ' · ${_ageCaption(partner)}',
                              style: AppFonts.onest(size: 14.5, weight: 500, color: cs.onSurfaceVariant),
                            ),
                        ]),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  onPressed: _openRoute,
                  icon: const Icon(Icons.directions_rounded, size: 22),
                  label: Text(s.liveMapRoute),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    shape: const StadiumBorder(),
                    backgroundColor: cs.secondaryContainer,
                    foregroundColor: cs.onSecondaryContainer,
                    textStyle: AppFonts.onest(size: 15, weight: 700),
                  ),
                ),
              ],
            );
  }

  /// Партнёр не делится местом: строка с его лицом и «Попросить» — не
  /// заглушка на весь экран.
  Widget _notSharingRow(ColorScheme cs) {
    final me = _me;
    return Container(
      key: const ValueKey('live-not-sharing'),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(22)),
      child: Row(
        children: [
          AvatarFace(
            shape: _partnerShape,
            size: 40,
            avatarUrl: widget.partnerAvatarUrl,
            name: widget.partnerName,
            fill: cs.secondaryContainer,
            onFill: cs.onSecondaryContainer,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trKey('wp.notSharing').replaceAll('{name}', widget.partnerName),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.onest(size: 15, weight: 600, color: cs.onSurface, height: 1.25),
                ),
                if (me != null)
                  Text(
                    trKey('wp.youSharing'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.onest(size: 13, weight: 500, color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: const ValueKey('live-ask'),
            onPressed: _asking || _asked ? null : _ask,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: const StadiumBorder(),
              textStyle: AppFonts.onest(size: 14, weight: 600),
            ),
            child: _asked ? const Icon(Icons.check_rounded, size: 20) : Text(trKey('wp.ask')),
          ),
        ],
      ),
    );
  }

  bool _asking = false, _asked = false;

  Future<void> _ask() async {
    HapticFeedback.lightImpact();
    setState(() => _asking = true);
    final r = await LiveAskService.instance.ask(widget.pairId);
    if (!mounted) return;
    setState(() {
      _asking = false;
      _asked = r != LiveAskResult.failed;
    });
    _showToast(switch (r) {
      LiveAskResult.sent => trKey('wp.askSent').replaceAll('{name}', widget.partnerName),
      LiveAskResult.tooSoon => trKey('wp.askWait'),
      LiveAskResult.failed => trKey('wp.askFail'),
    });
  }

  /// «Наши места · 12 мест · 5 стран» и лента мест.
  Widget _placesBlock(ColorScheme cs) {
    final sum = _summary;
    final counts = [
      wpCount('places', sum.places),
      if (sum.countries > 0) wpCount('countries', sum.countries),
    ].join(' · ');
    return Column(
      key: const ValueKey('live-places'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(trKey('wp.ourPlaces'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.unbounded(size: 17, weight: 700, color: cs.onSurface)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(counts,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.onest(size: 13.5, weight: 500, color: cs.onSurfaceVariant)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          // Плитка 116 и две строки подписи — по шрифту телефона.
          height: 124 + MediaQuery.textScalerOf(context).scale(19) + MediaQuery.textScalerOf(context).scale(18),
          child: ListView.separated(
            key: const ValueKey('live-strip'),
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: _strip.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) => PlaceStripCard(
              key: ValueKey('strip-${_strip[i].key}'),
              cluster: _strip[i],
              me: _me,
              selected: _selected?.key == _strip[i].key,
              onTap: () => _onStripTap(_strip[i]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _toastView(ColorScheme cs) {
    final text = _toast;
    return Positioned(
      left: 16,
      right: 16,
      bottom: _panelHeight + 12,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: text == null ? 0 : 1,
          duration: const Duration(milliseconds: 200),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(color: cs.inverseSurface, borderRadius: BorderRadius.circular(22)),
              child: Text(
                text ?? '',
                style: AppFonts.onest(size: 14, weight: 600, color: cs.onInverseSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// «Обновлено 2 д. назад» — или null, пока точка свежая.
  String? _ageCaption(LivePoint? point) {
    if (point == null) return null;
    final age = LivePointAge.of(point.updatedAt, nowMs: DateTime.now().millisecondsSinceEpoch);
    if (!age.needsCaption) return null;
    final s = LocaleService.current;
    final ago = switch (age.unit) {
      LivePointAgeUnit.minutes => s.minutesAgo(age.value),
      LivePointAgeUnit.hours => s.hoursAgo(age.value),
      _ => s.daysAgo(age.value),
    };
    return '${s.liveMapUpdated} $ago';
  }

  bool _isStale(int updatedAt) {
    if (updatedAt <= 0) return false;
    return LivePointAge.of(updatedAt, nowMs: DateTime.now().millisecondsSinceEpoch).needsCaption;
  }
}

/// Круглая кнопка поверх карты: инверсная поверхность, как у остальной
/// «хромы» экрана, без теней.
class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final ColorScheme cs;
  final bool squircle;

  const _RoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.cs,
    this.squircle = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(squircle ? 18 : 24);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: cs.inverseSurface,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: SizedBox(
            width: squircle ? 52 : 48,
            height: squircle ? 52 : 48,
            child: Icon(icon, color: cs.onInverseSurface, size: 24),
          ),
        ),
      ),
    );
  }
}

/// Переключатель «Глобус · Карта».
class _ModeSwitch extends StatelessWidget {
  final ColorScheme cs;
  final bool globe;
  final String globeLabel, mapLabel;
  final VoidCallback onGlobe, onMap;

  const _ModeSwitch({
    required this.cs,
    required this.globe,
    required this.globeLabel,
    required this.mapLabel,
    required this.onGlobe,
    required this.onMap,
  });

  @override
  Widget build(BuildContext context) {
    final on = cs.inversePrimary;
    final onText = ThemeData.estimateBrightnessForColor(on) == Brightness.dark ? Colors.white : const Color(0xFF1B1516);
    Widget part(String label, bool selected, VoidCallback tap) => Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            onTap: selected ? null : tap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? on : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                label,
                style: AppFonts.onest(size: 14, weight: 600, color: selected ? onText : cs.onInverseSurface),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: cs.inverseSurface, borderRadius: BorderRadius.circular(24)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          part(globeLabel, globe, onGlobe),
          const SizedBox(width: 2),
          part(mapLabel, !globe, onMap),
        ],
      ),
    );
  }
}

/// Сообщает размер ребёнка после раскладки: высота панели нужна, чтобы шар и
/// камера карты держали пару в свободной части экрана.
class _MeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onChange;

  const _MeasureSize({required this.onChange, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _MeasureSizeBox(onChange);

  @override
  void updateRenderObject(BuildContext context, covariant _MeasureSizeBox renderObject) {
    renderObject.onChange = onChange;
  }
}

class _MeasureSizeBox extends RenderProxyBox {
  ValueChanged<Size> onChange;
  Size? _last;

  _MeasureSizeBox(this.onChange);

  @override
  void performLayout() {
    super.performLayout();
    final s = size;
    if (s == _last) return;
    _last = s;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChange(s));
  }
}
