import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_new_shapes/material_new_shapes.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../dict_strings.dart' show trKey;
import '../l10n/trips_text.dart' show trCount;
import '../l10n/where_places_text.dart';
import '../models/geo_arc.dart';
import '../models/globe_math.dart';
import '../models/live_point_age.dart';
import '../models/memory.dart';
import '../models/mood_entry.dart' show MoodGenders;
import '../models/pair_countries.dart';
import '../models/pair_places.dart';
import '../models/pair_point.dart';
import '../models/trip.dart';
import '../services/countries_service.dart';
import '../services/live_ask_service.dart';
import '../services/live_location_service.dart';
import '../services/map/country_names.dart';
import '../services/trip_shelf.dart';
import '../services/map/country_shapes.dart';
import '../services/memory_repository.dart';
import '../services/pair_point_repository.dart';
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
import '../widgets/map/country_colors.dart';
import '../widgets/map/country_layer.dart';
import '../widgets/map/country_panel.dart';
import '../widgets/map/globe_pins.dart';
import '../widgets/map/globe_view.dart';
import '../widgets/map/land_shapes.dart';
import '../widgets/map/map_arc_layer.dart';
import '../widgets/map/map_balloon.dart';
import '../widgets/map/place_marker.dart';
import '../widgets/map/point_pin.dart';
import '../widgets/trips/trip_stamp.dart';
import '../widgets/common/balanced_chips.dart';
import '../widgets/common/fit_text.dart' show textWidth;
import 'countries/country_dream_screen.dart';
import 'countries/country_list_screen.dart';
import 'countries/country_share_screen.dart';
import 'point_form_screen.dart';
import 'trips/country_journal_screen.dart';
import 'trips/trip_scope.dart';
import 'trips/trip_screen.dart';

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

  /// Пол партнёра из профиля (`female`/`male`): пример пуша в форме точки.
  final String partnerGender;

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

  /// Подмена точки партнёра в тестах (вместо канала пары).
  @visibleForTesting
  static Stream<LivePoint?> Function(String pairId, String partnerUid)? debugPartner;

  /// Без подложки карты: снимкам в тестах (её отрисовщик живёт в фоновом
  /// изоляте, и снятие экрана роняет тест его отменой).
  @visibleForTesting
  static bool debugNoTiles = false;

  /// Подмена «Наших точек» в тестах (вместо кэша и канала пары).
  @visibleForTesting
  static Stream<List<PairPoint>> Function(String pairId)? debugPoints;

  /// Свой номер в тестах: без входа стран на карте нет.
  @visibleForTesting
  static String? debugMyUid;

  const LiveMapScreen({
    super.key,
    required this.pairId,
    required this.partnerUid,
    required this.partnerName,
    required this.partnerAvatarUrl,
    required this.myAvatarUrl,
    required this.theme,
    this.partnerGender = '',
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

  /// Все записи пары, и без места: заметка из поездки тоже в журнале.
  List<Memory> _all = const [];
  TripShelf? _shelf;

  // ── Наши точки (TOG-7): дом, работа — пара отмечает сама ─────────────────
  StreamSubscription<List<PairPoint>>? _pointSub;
  List<PairPoint> _points = const [];
  CountryShapes? _countries;

  // ── Страны пары (макет https://claude.ai/artifact/3bAuuB3V8XJbqpGUqoz5AP) ──
  CountryNames? _names;
  Map<String, CountryKind> _kinds = const {};
  CountryFilter? _filter;

  /// Страна, чья карточка открыта.
  String? _country;

  /// Страна каждой стопки ленты и год первого воспоминания из страны.
  Map<String, String> _clusterCountry = const {};
  Map<String, int> _memoryYear = const {};

  /// Только что закрашенные страны поднимаются над сушей.
  Set<String> _rising = const {};
  late final AnimationController _rise =
      AnimationController(vsync: this, value: 1, duration: const Duration(milliseconds: 700));

  /// 1 — на шаре люди и фото, 0 — одни страны (фильтр, карточка без фото).
  late final AnimationController _crowd =
      AnimationController(vsync: this, value: 1, duration: const Duration(milliseconds: 320));

  /// Полёт шара к стране и вид, на котором он остался; null — вид по людям и
  /// местам.
  late final AnimationController _flight = AnimationController(vsync: this);
  GlobeView? _held, _flyFrom, _flyTo;
  double _pinchRadius = 0;

  String get _myUid => LiveMapScreen.debugMyUid ?? PocketBaseService().userId ?? '';

  /// Страны — дело пары: без неё, без входа и без контуров их нет.
  bool get _countriesOn =>
      _countries != null && _names != null && _hasPartner && widget.pairId.isNotEmpty && _myUid.isNotEmpty;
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

  /// Высота содержимого панели и её верхней части (люди и счёт стран).
  double _contentHeight = 0, _headHeight = 0;
  Offset _focus = Offset.zero;

  bool get _inMap => _mode.value >= 1 && !_mode.isAnimating;

  /// Оба на карте — есть дуга, «Скучаю» и маршрут к партнёру.
  bool get _paired => _me != null && _partner != null;

  /// Есть что показать: я, партнёр или места. Экран и глобус работают и
  /// без точки партнёра (раньше ждали её на весь экран).
  bool get _hasAnything => _me != null || _partner != null || _places.isNotEmpty || _countriesOn;

  /// Есть ли партнёр вообще: без пары (`solo`) строки о нём и «Попросить» нет.
  bool get _hasPartner => widget.partnerUid.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final watch = LiveMapScreen.debugPartner ?? LiveLocationService.instance.watchPartner;
    _partnerSub = watch(widget.pairId, widget.partnerUid).listen(_onPartner);
    LiveLocationService.instance.sharingEnabled.addListener(_onSharingChanged);
    _startMyStream();
    _loadShapes();
    _watchPoints();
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
    if (_hasPartner && widget.pairId.isNotEmpty && _myUid.isNotEmpty) {
      CountriesService.instance.addListener(_onCountries);
      unawaited(CountriesService.instance.bind(widget.pairId, _myUid, widget.partnerUid));
      CountryNames.load().then((n) {
        if (!mounted) return;
        _names = n;
        _onCountries();
      }).catchError((Object e) => debugPrint('LiveMap country names: $e'));
    }
  }

  void _startPlaces() {
    CountryShapes.load().then((c) {
      if (!mounted) return;
      _countries = c;
      _setPlaces(_places);
    }).catchError((Object e) => debugPrint('LiveMap countries: $e'));
    final given = widget.memories;
    if (given != null) {
      _all = given;
      _setPlaces(mappableMemories(given, secretUnlocked: widget.secretUnlocked));
      return;
    }
    if (widget.pairId.isEmpty) return;
    _memSub = MemoryRepository.instance.watch(widget.pairId).listen(
          (all) {
            _all = all;
            _setPlaces(mappableMemories(all));
          },
          onError: (Object e) => debugPrint('LiveMap memories: $e'),
        );
  }

  void _setPlaces(List<Memory> places) {
    if (!mounted) return;
    final c = _countries;
    setState(() {
      _places = places;
      _globeClusters = null;
      _mapClusterCache = null;
      _summary = summarizePlaces(places, countryOf: (lat, lng) => c?.countryOf(lat, lng));
      _strip = _stripOf(places);
      final sel = _selected;
      if (sel != null && !places.any((m) => m.id == sel.memories.first.id)) _selected = null;
    });
    _countMemoryCountries(places);
    _decide();
  }

  /// Воспоминание из страны доказывает: автор там был.
  void _countMemoryCountries(List<Memory> places) {
    final c = _countries;
    if (c == null || !_hasPartner) return;
    final mine = <String>{}, partner = <String>{};
    final years = <String, int>{};
    for (final m in places) {
      final code = c.countryOf(m.latitude!, m.longitude!);
      if (code == null) continue;
      if (m.authorUid == _myUid) {
        mine.add(code);
      } else if (m.authorUid == widget.partnerUid) {
        partner.add(code);
      } else {
        continue;
      }
      final y = m.createdAt.year;
      if (y < (years[code] ?? 9999)) years[code] = y;
    }
    _memoryYear = years;
    _clusterCountry = {
      for (final k in _strip)
        k.key: ?c.countryOf(k.center.latitude, k.center.longitude),
    };
    if (CountriesService.instance.groupId == widget.pairId) CountriesService.instance.setMemories(mine, partner);
    _memoryCountries = (mine, partner);
    _onCountries();
  }

  (Set<String>, Set<String>) _memoryCountries = (const {}, const {});

  void _onCountries() {
    if (!mounted) return;
    final svc = CountriesService.instance;
    if (svc.groupId == widget.pairId) {
      // Привязка к паре обнуляет страны из воспоминаний — отдаём их снова.
      final (mine, partner) = _memoryCountries;
      if (mine.length != svc.data.memoryMine.length || partner.length != svc.data.memoryPartner.length) {
        svc.setMemories(mine, partner);
        return;
      }
    }
    final next = svc.data.kinds;
    final fresh = {
      for (final e in next.entries)
        if (e.value.visited && !(_kinds[e.key]?.visited ?? false)) e.key,
    };
    // Первая загрузка — не событие: поднимаются только новые отметки.
    if (_kinds.isNotEmpty && fresh.isNotEmpty && fresh.length < 4 && !MediaQuery.disableAnimationsOf(context)) {
      _rising = fresh;
      _rise.forward(from: 0);
    }
    setState(() {
      _kinds = next;
      _shelf = _countriesOn && svc.groupId == widget.pairId
          ? TripShelf.of(_all, svc.trips, shapes: _countries, secretUnlocked: widget.secretUnlocked)
          : null;
    });
    _decide();
    if (svc.dream != null && _countriesOn) WidgetsBinding.instance.addPostFrameCallback((_) => _showDream());
  }

  CountryKit _kit(ColorScheme cs, MapPalette palette) => CountryKit(
        shapes: _countries!,
        names: _names!,
        data: CountriesService.instance.data,
        colors: CountryColors.of(cs, palette),
        partnerName: widget.partnerName,
        myGender: MoodGenders.mine,
        partnerGender: widget.partnerGender,
        myUid: _myUid,
        partnerUid: widget.partnerUid,
      );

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

  /// Точки только у пары: без партнёра сообщать некому.
  void _watchPoints() {
    if (widget.pairId.isEmpty || !_hasPartner) return;
    final watch = LiveMapScreen.debugPoints ?? PairPointRepository.instance.watch;
    _pointSub = watch(widget.pairId).listen(
      (list) {
        if (mounted) setState(() => _points = list);
      },
      onError: (Object e) => debugPrint('LiveMap points: $e'),
    );
  }

  Future<void> _openPoint({PairPoint? edit}) async {
    HapticFeedback.selectionClick();
    await openPointForm(
      context,
      groupId: widget.pairId,
      partnerUid: widget.partnerUid,
      partnerName: widget.partnerName,
      partnerGender: widget.partnerGender,
      theme: widget.theme,
      edit: edit,
      start: edit == null ? (_me ?? _partner?.latLng) : null,
    );
  }

  @override
  void dispose() {
    _partnerSub?.cancel();
    _memSub?.cancel();
    _pointSub?.cancel();
    LiveLocationService.instance.sharingEnabled.removeListener(_onSharingChanged);
    _meFeed?.dispose();
    _decideTimer?.cancel();
    _toastTimer?.cancel();
    CountriesService.instance.removeListener(_onCountries);
    _drag.dispose();
    _rise.dispose();
    _crowd.dispose();
    _flight.dispose();
    _view.dispose();
    _scroll.dispose();
    _mode.dispose();
    _fly.dispose();
    _bump.dispose();
    _sheet.dispose();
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
    setState(() {
      _partner = p;
      // Партнёр точно не делится — ждать нечего: решаем сразу, а не через
      // четыре секунды скачком с карты на шар.
      if (p == null) _waited = true;
    });
    _decide(force: p == null);
  }

  void _onSharingChanged() {
    if (mounted) setState(() {});
  }

  bool _enabling = false;

  /// «Поделиться» своим местом — тот же путь, что у карточки главной:
  /// разрешение спрашивает служба показа.
  Future<void> _enableSharing() async {
    HapticFeedback.lightImpact();
    setState(() => _enabling = true);
    final ok = await LiveLocationService.instance.setSharingEnabled(
      true,
      pairId: widget.pairId,
      partnerUid: widget.partnerUid,
    );
    if (!mounted) return;
    setState(() => _enabling = false);
    if (!ok) _showToast(LocaleService.current.liveMapPermissionDenied);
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
    // Ни точек, ни мест — остаются страны, а они только на шаре.
    if (spread > kGlobeStartMeters || _allPoints().isEmpty) {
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
    final from = _flyFrom, to = _flyTo;
    final GlobeView base;
    if (_flight.isAnimating && from != null && to != null) {
      final e = Curves.easeInOutCubic.transform(_flight.value);
      final far = math.max((to.lat - from.lat).abs(), wrap180(to.lon - from.lon).abs());
      // В дальний полёт шар чуть отъезжает, чтобы путь читался.
      final dip = far > 25 ? math.sin(math.pi * _flight.value) * math.min(.4, far / 180) : 0.0;
      base = GlobeView(
        lat: from.lat + (to.lat - from.lat) * e,
        lon: from.lon + wrap180(to.lon - from.lon) * e,
        radius: math.exp(math.log(from.radius) + math.log(to.radius / from.radius) * e) * (1 - dip),
      );
    } else {
      base = _held ?? _autoView();
    }
    final drag = _drag.value;
    return GlobeView(
      lat: (base.lat + drag.dy).clamp(-80.0, 80.0).toDouble(),
      lon: base.lon + drag.dx,
      radius: base.radius,
    );
  }

  /// Полёт к виду [to]; null — назад, к людям и местам.
  void _flyView(GlobeView? to) {
    final from = _restView();
    _drag.value = Offset.zero;
    final end = to ?? (_autoView());
    _flyFrom = from;
    _flyTo = end;
    _held = to;
    if (MediaQuery.disableAnimationsOf(context) || _mode.value > 0) {
      _flight.value = 1;
      return;
    }
    final way = math.max((end.lat - from.lat).abs(), wrap180(end.lon - from.lon).abs());
    _flight.duration = Duration(milliseconds: (650 + way * 9).clamp(650, 1300).round());
    _flight.forward(from: 0);
  }

  /// Палец на шаре: полёт замирает там, где застали.
  void _catchFlight() {
    if (!_flight.isAnimating) return;
    final now = _restView();
    _flight.stop();
    _held = now;
    _drag.value = Offset.zero;
  }

  GlobeView _countryView(CountryShape c) {
    final w = _size.width;
    final r = (.3 * w / math.max(c.size * math.pi / 180, 1e-4)).clamp(.75 * w, 3.4 * w).toDouble();
    return GlobeView(lat: c.pinLat.clamp(-70.0, 70.0), lon: c.pinLng, radius: r);
  }

  GlobeView _autoView() {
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
    final pointless = _allPoints().isEmpty;
    final r = (.42 * w / math.max(ang, 1e-4)).clamp(.42 * w, 1.45 * w).toDouble();
    return GlobeView(lat: mid.latitude, lon: mid.longitude, radius: pointless ? .8 * w : r);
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
    final picked = _countries?.byCode[_country];
    if (only == null && picked != null) {
      final a = picked.size / 2, b = a / math.max(.2, math.cos(picked.pinLat * math.pi / 180));
      only = [
        LatLng((picked.pinLat - a).clamp(-80.0, 80.0), (picked.pinLng - b).clamp(-179.0, 179.0)),
        LatLng((picked.pinLat + a).clamp(-80.0, 80.0), (picked.pinLng + b).clamp(-179.0, 179.0)),
      ];
    }
    _catchFlight();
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
    if (_country == null && _filter == null) _held = null;
    _transition = _transitionFor(_map.camera, _restView());
    HapticFeedback.selectionClick();
    setState(() {});
    _mode.animateBack(0, duration: _timeFor(_mode.value), curve: Curves.linear);
  }

  /// Как точка сферы попадает на экран в этот кадр.
  GlobeScene? _scene() {
    if (!_hasAnything || _size.isEmpty) return null;
    _focusAt();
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
          _sheetMax = box.maxHeight - _topBar - 24;
          _panelTop = box.maxHeight - _panelHeight;
          _inset = media.padding.bottom;
          final kit = _countriesOn ? _kit(cs, palette) : null;
          return Stack(
            children: [
              // Свой слой: поворот шара не перерисовывает панель и кнопки, и наоборот.
              Positioned.fill(child: RepaintBoundary(child: _globeLayer(palette, kit))),
              Positioned.fill(child: _mapLayer(palette, cs)),
              Positioned.fill(child: _crowdFade(_overlayPlaces())),
              Positioned.fill(child: _crowdFade(_overlayBalloons(cs, palette))),
              _topControls(cs),
              _sideButtons(cs),
              AnimatedBuilder(
                animation: _sheet,
                builder: (_, child) =>
                    Positioned(left: 0, right: 0, bottom: 0, height: math.max(0, _sheet.value), child: child!),
                child: _panel(cs, media.padding.bottom, kit),
              ),
              _toastView(cs),
            ],
          );
        }),
      ),
    );
  }

  Offset _focusAt() => _focus = Offset(_size.width / 2, (_topBar + _size.height - _view.value) / 2);

  /// Страны под этот кадр: подъём свежих, выбранная, фильтр.
  CountryLayer _countryLayer(CountryKit kit) => CountryLayer(
        shapes: kit.shapes,
        kinds: _kinds,
        colors: kit.colors,
        lift: _rise.isAnimating
            ? {for (final c in _rising) c: Curves.easeOutCubic.transform(_rise.value)}
            : const {},
        selected: _country,
        filter: _filter,
        hearts: 1 - _crowd.value,
      );

  DateTime _lastTap = DateTime(2000);
  Offset _lastTapAt = Offset.zero;

  /// Касание шара: страна под пальцем — её карточка, море закрывает. Второе
  /// касание следом — приближение к карте. Штатный onDoubleTap здесь держал
  /// бы каждое касание треть секунды.
  void _onGlobeTap(TapUpDetails d, CountryKit? kit) {
    final now = DateTime.now();
    final twice = now.difference(_lastTap).inMilliseconds < 300 && (d.localPosition - _lastTapAt).distance < 40;
    _lastTap = twice ? DateTime(2000) : now;
    _lastTapAt = d.localPosition;
    if (twice) {
      if (_country != null) setState(() => _country = null);
      unawaited(_goMap());
      return;
    }
    final scene = _scene();
    if (kit == null || scene == null) return;
    final hit = CountryLayer.hit(d.localPosition, scene, kit.shapes);
    if (hit != null && kit.listed(hit.code)) {
      _pickCountry(hit.code);
    } else if (_country != null || _filter != null) {
      _closeCountry();
    }
  }

  void _pickCountry(String code) {
    final shape = _countries?.byCode[code];
    if (shape == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _country = code;
      _filter = null;
      _selected = null;
    });
    _crowdTo(_clusterCountry.containsValue(code));
    _flyView(_countryView(shape));
    if (_mode.value > 0) _goGlobe();
    _showPanel();
  }

  void _closeCountry() {
    HapticFeedback.selectionClick();
    setState(() {
      _country = null;
      _filter = null;
    });
    _crowdTo(true);
    _flyView(null);
    _snapTo(_Snap.head);
  }

  void _crowdTo(bool on) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _crowd.value = on ? 1 : 0;
      return;
    }
    _crowd.animateTo(on ? 1 : 0, curve: Curves.easeInOut);
  }

  /// Счёт стран — он же фильтр: фото и люди уходят, остаются эти страны.
  void _onCount(CountryFilter f, CountryKit kit) {
    HapticFeedback.selectionClick();
    final next = _filter == f ? null : f;
    setState(() => _filter = next);
    _crowdTo(next == null);
    final codes = next == null ? const <String>[] : kit.data.where(next.shows);
    _flyView(codes.isEmpty ? null : viewOfCountries(kit, codes, _size.width));
    if (_mode.value > 0) _goGlobe();
    _snapTo(_Snap.head);
  }

  Future<void> _toggleWant(String code) async {
    final svc = CountriesService.instance, d = svc.data;
    HapticFeedback.lightImpact();
    final on = !(d.mine[code]?.want ?? false);
    if (on && (d.partner[code]?.want ?? false)) {
      HapticFeedback.mediumImpact();
      _showToast(trKey('wc.match').replaceAll('{name}', widget.partnerName));
    }
    await svc.setWant(code, on);
  }

  // ── Журнал поездок ──────────────────────────────────────────────────────

  TripScope _tripScope() {
    final cs = ProfileTheme.schemeFor(widget.theme);
    final open = widget.onOpenMemory;
    final here = ModalRoute.of(context);
    return TripScope(
      kit: () => _kit(cs, MapTiles.paletteOf(widget.theme)),
      memories: () => _all,
      theme: ProfileTheme.data(cs),
      secretUnlocked: widget.secretUnlocked,
      // Запись открывает лента: сперва возвращаемся к карте, её закроет сам
      // вызывающий.
      onOpenMemory: open == null || here == null
          ? null
          : (m) {
              Navigator.of(context).popUntil((r) => r == here);
              open(m);
            },
    );
  }

  void _openTrip(String id, {bool fresh = false}) {
    HapticFeedback.selectionClick();
    _visit(TripScreen.open(context, _tripScope(), id, fresh: fresh));
  }

  void _openJournal(String code) {
    HapticFeedback.selectionClick();
    _visit(Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => CountryJournalScreen(scope: _tripScope(), code: code))));
  }

  void _newTrip(String code) {
    HapticFeedback.selectionClick();
    _visit(addTrip(context, _tripScope(), code: code));
  }

  /// Вернулись из журнала на карту: мечта, что сбылась там, поздравляет здесь.
  void _visit(Future<void> screen) => unawaited(screen.then((_) => _showDream()));

  Future<void> _openCountryList(CountryKit kit) async {
    HapticFeedback.selectionClick();
    final theme = ProfileTheme.data(ProfileTheme.schemeFor(widget.theme));
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => CountryListScreen(kit: kit, theme: theme)),
    );
    if (code != null && mounted) _pickCountry(code);
  }

  void _shareCountries(CountryKit kit, MapPalette palette) {
    HapticFeedback.selectionClick();
    final theme = ProfileTheme.data(ProfileTheme.schemeFor(widget.theme));
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => CountryShareScreen(kit: kit, theme: theme, palette: palette)),
    );
  }

  /// «Мечта сбылась» — один раз: свою отметку и отметку партнёра.
  void _showDream() {
    if (!mounted || !_countriesOn || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final code = CountriesService.instance.takeDream();
    if (code == null || !_countries!.byCode.containsKey(code)) return;
    final cs = ProfileTheme.schemeFor(widget.theme);
    Navigator.of(context).push<void>(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (_, _, _) => CountryDreamScreen(
        kit: _kit(cs, MapTiles.paletteOf(widget.theme)),
        code: code,
        theme: ProfileTheme.data(cs),
      ),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  Widget _globeLayer(MapPalette palette, CountryKit? kit) {
    return AnimatedBuilder(
      animation: Listenable.merge([_mode, _flyValue, _drag, _flight, _view, _rise, _crowd]),
      builder: (context, _) {
        if (_inMap) return const SizedBox.shrink();
        final scene = _scene();
        if (scene == null) return const SizedBox.shrink();
        final land = scene.radius > 700 ? (_land50 ?? _land110) : (_land110 ?? _land50);
        final arc = _paired ? scene.arc(greatCircle(_me!, _partner!.latLng, segments: 64)) : const <Offset>[];
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _onGlobeTap(d, kit),
          onScaleStart: (_) {
            _scaledToMap = false;
            _catchFlight();
            _pinchRadius = _restView().radius;
          },
          onScaleUpdate: (d) {
            if (_mode.isAnimating || _mode.value > 0) return;
            if (d.pointerCount >= 2) {
              if (_scaledToMap) return;
              // Щипок меняет размер шара; ближе обычного вида — уже карта.
              final w = _size.width;
              final near = math.max(_pinchRadius, _autoView().radius);
              final want = _pinchRadius * d.scale;
              if (want > near * 1.18) {
                _scaledToMap = true;
                _goMap();
                return;
              }
              final now = _restView();
              _held = GlobeView(lat: now.lat, lon: now.lon, radius: want.clamp(.42 * w, near).toDouble());
              // Уведомитель молчит на равном значении, а размер уже другой.
              _drag.value = _drag.value == Offset.zero ? const Offset(1e-9, 0) : Offset.zero;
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
              countries: kit == null ? null : _countryLayer(kit),
              arcOpacity: _crowd.value,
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
            if (!LiveMapScreen.debugNoTiles) ThemedMapLayer(theme: widget.theme),
            if (_inMap && _points.isNotEmpty) ...[
              PointZoneLayer(zones: [for (final p in _points) PointZone(p.at, p.radius, pointTone(p.icon, cs))]),
              MarkerLayer(
                markers: [
                  for (final p in _points)
                    Marker(
                      key: ValueKey('point-${p.id}'),
                      point: p.at,
                      // Маленькую булавку нажимать так же легко, как обычную.
                      width: kPointPinSize * math.max(1, p.pinScale),
                      height: PointPin.heightFor(kPointPinSize * math.max(1, p.pinScale)),
                      // Остриё капли — в самой точке.
                      alignment: Alignment.topCenter,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _openPoint(edit: p),
                        child: Semantics(
                          button: true,
                          label: p.name,
                          child: Align(alignment: Alignment.bottomCenter, child: pairPointPin(p, cs)),
                        ),
                      ),
                    ),
                ],
              ),
              // Кто сейчас в точке — подпись под остриём, как в макете.
              MarkerLayer(
                markers: [
                  for (final p in _points)
                    if (_whoInPoint(p) case final who?)
                      Marker(
                        key: ValueKey('point-label-${p.id}'),
                        point: p.at,
                        width: 220,
                        height: 30,
                        alignment: Alignment.bottomCenter,
                        child: IgnorePointer(
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: Container(
                              margin: const EdgeInsets.only(top: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: cs.inverseSurface,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text('${p.name} · $who',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppFonts.onest(size: 12.5, weight: 600, color: cs.onInverseSurface)),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ],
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

  ({double zoom, List<PlaceCluster> clusters})? _mapClusterCache;

  /// Стопки меток на карте под текущий зум: собираются раз на шаг зума
  /// ([_markerZoom] меняется на четверть), а не на каждой перестройке.
  List<PlaceCluster> _mapClusters() {
    final cached = _mapClusterCache;
    if (cached != null && cached.zoom == _markerZoom) return cached.clusters;
    final lat = _me?.latitude ?? (_strip.isEmpty ? 45.0 : _strip.first.center.latitude);
    final clusters = clusterPlaces(_places, meters: mapMetersPerPx(_markerZoom, lat) * _clusterPx);
    _mapClusterCache = (zoom: _markerZoom, clusters: clusters);
    return clusters;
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
      setState(() {
        _selected = splits ? null : c;
        _country = null;
      });
      if (!splits) _showPanel();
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
    setState(() {
      _selected = c;
      _country = null;
    });
    _showPanel();
    try {
      _map.move(c.center, math.max(_map.camera.zoom, 14));
    } catch (_) {}
  }

  /// Выбрали место при свёрнутой панели — она выезжает с его карточкой.
  void _showPanel() {
    _snapTo(_Snap.full);
  }

  /// Касание карточки ленты: место крупно и его карточка.
  void _onStripTap(PlaceCluster c) {
    HapticFeedback.selectionClick();
    setState(() {
      _selected = c;
      _country = null;
      _filter = null;
    });
    _crowdTo(true);
    _showPanel();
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

  Widget _crowdFade(Widget child) => AnimatedBuilder(
        animation: _crowd,
        child: child,
        builder: (_, child) => IgnorePointer(
          ignoring: _crowd.value < .5,
          child: Opacity(opacity: _crowd.value, child: child),
        ),
      );

  /// Метки поверх шара и развёртки: там карты ещё нет. Обратная сторона
  /// шара меток не показывает.
  Widget _overlayPlaces() {
    if (_places.isEmpty) return const SizedBox.shrink();
    final moves = Listenable.merge([_mode, _drag, _flight, _view]);
    // Стопки меняются только вместе с размером шара, поворот их не трогает.
    return RebuildWhen<List<PlaceCluster>?>(
      on: moves,
      pick: () {
        if (_inMap) return null;
        final scene = _scene();
        return scene == null ? null : _globeClustersFor(scene.radius);
      },
      builder: (context, clusters) {
        if (clusters == null) return const SizedBox.shrink();
        const half = (kPlaceMarkerSize + 26) / 2;
        return GlobePins(
          moves: moves,
          at: (i) => switch (_scene()?.toScreen(clusters[i].center)) {
            final at? => at - const Offset(half, half),
            null => null,
          },
          children: [
            for (final c in clusters)
              SizedBox.square(
                key: ValueKey('place-${c.key}'),
                dimension: half * 2,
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
        animation: _mode,
        builder: (context, _) {
          if (_inMap) return const SizedBox.shrink();
          final me = _me, partner = _partner?.latLng;
          final who = [?me, ?partner];
          return GlobePins(
            moves: Listenable.merge([_mode, _drag, _flight, _view]),
            at: (i) => switch (_scene()?.toScreen(who[i])) {
              final at? => at - const Offset(kBalloonWidth / 2, kBalloonDotY),
              null => null,
            },
            children: [
              if (me != null) _myBalloon(cs, palette),
              if (partner != null) _partnerBalloon(cs, palette),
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
    final stale = p != null && _isStale(p);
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

  /// Верх по макету «Б»: «назад» и плашка «Совместная карта · 12 мест».
  /// Шар и карта переключаются боковой кнопкой, щипком и двойным касанием.
  Widget _topControls(ColorScheme cs) {
    final s = LocaleService.current;
    final places = _summary.places;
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
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              key: const ValueKey('live-title'),
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              // На ступень темнее фона экрана: над шаром фон и есть
              // `surface`, и плашка того же цвета пропадала.
              decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(24)),
              child: Row(
                children: [
                  Icon(Icons.public_rounded, color: cs.primary, size: 22),
                  const SizedBox(width: 10),
                  // Название и «12 мест» целиком: на узком экране ужимаются
                  // вместе, одним масштабом, а не обрываются многоточием.
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            s.liveMapTitle,
                            maxLines: 1,
                            style: AppFonts.unbounded(size: 15, weight: 700, color: cs.onSurface),
                          ),
                          if (places > 0) ...[
                            const SizedBox(width: 10),
                            Text(
                              wpCount('places', places),
                              maxLines: 1,
                              style: AppFonts.onest(size: 13, weight: 600, color: cs.onSurfaceVariant),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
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
                    onTap: () => _goMap(),
                    cs: cs,
                    squircle: true,
                  )
                : Column(
                    key: const ValueKey('map'),
                    children: [
                      // Назад на шар — макет, артборд City.
                      if (_hasAnything)
                        _RoundButton(
                          key: const ValueKey('live-to-globe'),
                          icon: Icons.public_rounded,
                          tooltip: s.liveMapGlobe,
                          onTap: _goGlobe,
                          cs: cs,
                          squircle: true,
                          accent: true,
                        ),
                      if (_hasAnything) const SizedBox(height: 8),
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
  // ── Панель тянется ──────────────────────────────────────────────────────

  /// Высота панели на экране; тянется пальцем и доезжает пружиной.
  late final AnimationController _sheet = AnimationController.unbounded(vsync: this);

  /// Высота, под которую держится шар: до середины экрана он за панелью
  /// поднимается, а под раскрытой во весь рост стоит на месте.
  late final AnimationController _view = AnimationController.unbounded(vsync: this, value: 200);
  final ScrollController _scroll = ScrollController();
  _Snap _snap = _Snap.head;
  double _sheetMax = 600, _inset = 0;

  /// Сколько видно у свёрнутой панели: ручка и первая строка (мы или
  /// заголовок мест).
  static const double _peek = 118;
  static const double _handle = 26;

  bool get _onCard => _selected != null || _country != null;

  double get _fullHeight => math.min(_sheetMax, _handle + _contentHeight + 16 + _inset);

  /// Высота положения панели. Без стран середины нет: люди и места видны
  /// сразу, как раньше.
  double _heightOf(_Snap snap) {
    final full = _fullHeight;
    return switch (snap) {
      _Snap.full => full,
      _Snap.head =>
        _onCard || !_countriesOn || _headHeight == 0 ? full : math.min(full, _handle + _headHeight + 20 + _inset),
      _Snap.peek => math.min(full, _peek + _inset),
    };
  }

  /// Содержимое измерено или сменилось — панель доезжает до своей высоты.
  void _settle({double velocity = 0}) {
    if (_contentHeight == 0) return;
    final to = _heightOf(_snap);
    final view = _onCard ? _heightOf(_Snap.full) : _heightOf(_snap == _Snap.peek ? _Snap.peek : _Snap.head);
    if ((_panelHeight - view).abs() > .5) setState(() => _panelHeight = view);
    if (_sheet.value == 0 || MediaQuery.disableAnimationsOf(context)) {
      _sheet.value = to;
      _view.value = view;
      return;
    }
    _spring(_sheet, to, velocity);
    _spring(_view, view, 0);
  }

  static void _spring(AnimationController c, double to, double velocity) {
    if ((c.value - to).abs() < .5 && velocity.abs() < 1) {
      c.value = to;
      return;
    }
    c.animateWith(SpringSimulation(
      SpringDescription.withDampingRatio(mass: 1, stiffness: 420, ratio: 1),
      c.value,
      to,
      velocity,
    ));
  }

  void _snapTo(_Snap snap, {double velocity = 0}) {
    if (_snap != snap) HapticFeedback.selectionClick();
    _snap = snap;
    if (snap != _Snap.full && _scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic);
    }
    _settle(velocity: velocity);
  }

  void _onSheetDrag(DragUpdateDetails d) {
    final dy = d.delta.dy;
    final max = _heightOf(_Snap.full), min = _heightOf(_Snap.peek);
    final scrolled = _scroll.hasClients ? _scroll.offset : 0.0;
    // Раскрытая до потолка панель листается, у верха снова едет вниз.
    if (_sheet.value >= max - .5 && _scroll.hasClients && (dy < 0 || scrolled > 0)) {
      _scroll.jumpTo((scrolled - dy).clamp(0.0, _scroll.position.maxScrollExtent));
      return;
    }
    _sheet.value = (_sheet.value - dy).clamp(min, max);
  }

  /// Отпустили: быстрый жест решает направление, медленный — ближнее
  /// положение. Доезжает пружиной без отскока со скоростью пальца.
  void _onSheetEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final max = _heightOf(_Snap.full);
    if (_scroll.hasClients && _sheet.value >= max - .5 && (_scroll.offset > 0 || v < 0)) {
      _snap = _Snap.full;
      final p = _scroll.position;
      if (p is ScrollPositionWithSingleContext) p.goBallistic(-v);
      return;
    }
    final stops = [for (final s in _Snap.values) (s, _heightOf(s))]..sort((a, b) => a.$2.compareTo(b.$2));
    final h = _sheet.value;
    final next = v > 400
        ? stops.lastWhere((s) => s.$2 < h + 1, orElse: () => stops.first)
        : v < -400
            ? stops.firstWhere((s) => s.$2 > h - 1, orElse: () => stops.last)
            : stops.reduce((a, b) => (a.$2 - h).abs() <= (b.$2 - h).abs() ? a : b);
    _snapTo(next.$1, velocity: -v);
  }

  /// Ручка: раскрыть; раскрытую — сложить.
  void _onHandle() {
    final top = _heightOf(_Snap.full), head = _heightOf(_Snap.head);
    if (_sheet.value < top - 1) return _snapTo(_Snap.full);
    _snapTo(head < top - 1 ? _Snap.head : _Snap.peek);
  }

  Widget _panel(ColorScheme cs, double bottomInset, CountryKit? kit) {
    final sel = _selected, code = kit == null ? null : _country;
    final calm = MediaQuery.disableAnimationsOf(context);
    final Widget body;
    if (code != null) {
      body = KeyedSubtree(key: ValueKey('country-$code'), child: _countryCard(kit!, code));
    } else if (sel != null) {
      body = KeyedSubtree(key: ValueKey('card-${sel.key}'), child: _placeCard(sel, kit));
    } else {
      body = _mainPanel(cs, kit);
    }
    return GestureDetector(
      // Тянуть можно за всю панель: ленты листаются вбок, ей это не мешает.
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: _onSheetDrag,
      onVerticalDragEnd: _onSheetEnd,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: cs.surfaceContainer,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        ),
        child: SingleChildScrollView(
          controller: _scroll,
          // Листает сама панель: жест один на высоту и на содержимое.
          physics: const NeverScrollableScrollPhysics(),
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  button: true,
                  label: trKey('wp.close'),
                  child: GestureDetector(
                    key: const ValueKey('live-panel-handle'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _onHandle,
                    child: SizedBox(
                      height: _handle,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(color: cs.outlineVariant, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                    ),
                  ),
                ),
                AnimatedSwitcher(
                  duration: Duration(milliseconds: calm ? 0 : 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  // Уходящее не держит высоту: панель сразу едет к новой.
                  layoutBuilder: (current, previous) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final p in previous) Positioned(left: 0, right: 0, top: 0, child: p),
                      if (current != null)
                        _MeasureSize(
                          onChange: (s) {
                            if (!mounted || (s.height - _contentHeight).abs() < .5) return;
                            _contentHeight = s.height;
                            _settle();
                          },
                          child: current,
                        ),
                    ],
                  ),
                  child: body,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mainPanel(ColorScheme cs, CountryKit? kit) {
    final people = _peopleRows(cs);
    final shelf = _shelf, svc = CountriesService.instance;
    final guess = kit == null || shelf == null
        ? null
        : shelf.guesses.where((g) => kit.listed(g.code) && !svc.isHushed(g)).firstOrNull;
    // Про страну, где живут, поездку не предложить, а красить её порознь
    // неверно: о ней спрашиваем одним вопросом.
    final ask = guess != null || shelf == null ? null : kit?.data.askAmong(shelf.homes.contains);
    final palette = MapTiles.paletteOf(widget.theme);
    return Column(
      key: const ValueKey('panel-main'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MeasureSize(
          onChange: (s) {
            if (!mounted || (s.height - _headHeight).abs() < .5) return;
            _headHeight = s.height;
            _settle();
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...people,
              if (kit != null) ...[
                if (people.isNotEmpty) const SizedBox(height: 14),
                if (_kinds.isEmpty) _firstCountry(kit) else CountryCounts(kit: kit, filter: _filter, onTap: (f) => _onCount(f, kit)),
              ],
            ],
          ),
        ),
        if (kit != null) ...[
          if (guess != null) ...[
            const SizedBox(height: 14),
            TripGuessCard(
                guess: guess, scope: _tripScope(), shelf: shelf!, showCountry: true, onAdded: (t) => _openTrip(t.id, fresh: true)),
          ],
          if (ask != null) ...[
            const SizedBox(height: 14),
            CountryAsk(
              kit: kit,
              code: ask,
              onYes: () {
                HapticFeedback.mediumImpact();
                unawaited(svc.setTogether(ask, true, year: _memoryYear[ask]));
              },
              onNo: () {
                HapticFeedback.selectionClick();
                unawaited(CountriesService.instance.answerApart(ask));
              },
            ),
          ],
          const SizedBox(height: 14),
          CountryStrip(
            kit: kit,
            onPick: _pickCountry,
            onAll: () => _openCountryList(kit),
            onShare: _kinds.values.any((k) => k.visited) ? () => _shareCountries(kit, palette) : null,
          ),
        ],
        if (_strip.isNotEmpty && kit != null) ...[const SizedBox(height: 22), _placesBlock(cs)],
        if (_hasPartner && widget.pairId.isNotEmpty) ...[
          if (people.isNotEmpty) SizedBox(height: kit == null ? 18 : 22),
          _pointsBlock(cs),
        ],
        if (_strip.isNotEmpty && kit == null) ...[
          if (people.isNotEmpty || _hasPartner) const SizedBox(height: 18),
          _placesBlock(cs),
        ],
        if (_partner != null) ...[const SizedBox(height: 18), _routeButton(cs)],
      ],
    );
  }

  Widget _firstCountry(CountryKit kit) {
    final me = _me;
    final home = me == null ? null : kit.shapes.countryOf(me.latitude, me.longitude);
    final code = home != null && kit.listed(home) ? home : null;
    return CountryFirst(
      kit: kit,
      home: code,
      onTap: () => code == null ? unawaited(_openCountryList(kit)) : _pickCountry(code),
    );
  }

  Widget _placeCard(PlaceCluster sel, CountryKit? kit) {
    final code = _clusterCountry[sel.key] ??
        _countries?.countryOf(sel.center.latitude, sel.center.longitude);
    return PlaceCard(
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
        _snapTo(_Snap.head);
      },
      country: kit == null || code == null || !kit.listed(code)
          ? null
          : CountryRow(key: const ValueKey('place-country'), kit: kit, code: code, onTap: () => _pickCountry(code)),
    );
  }

  Widget _countryCard(CountryKit kit, String code) {
    final photos = [for (final c in _strip) if (_clusterCountry[c.key] == code) c];
    final shelf = _shelf;
    final trips = shelf?.book.inCountry(code).reversed.toList() ?? const [];
    final days = shelf?.book.daysIn(code) ?? 0;
    final guess = shelf?.guesses
        .where((g) => g.code == code && !CountriesService.instance.isHushed(g))
        .firstOrNull;
    return CountryCard(
      kit: kit,
      code: code,
      summary: [
        if (trips.isNotEmpty) trCount('visits', trips.length),
        if (days > 0) trCount('days', days),
      ].join(', '),
      stamps: trips.isEmpty ? null : _stamps(shelf!, trips),
      guess: guess == null
          ? null
          : TripGuessCard(
              guess: guess, scope: _tripScope(), shelf: shelf!, onAdded: (t) => _openTrip(t.id, fresh: true)),
      onClose: _closeCountry,
      onTrip: () => _newTrip(code),
      onJournal: () => _openJournal(code),
      onWant: () => unawaited(_toggleWant(code)),
      photos: photos.isEmpty || trips.isNotEmpty || guess != null
          ? null
          : SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: photos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => Semantics(
                  button: true,
                  label: placeTitle(photos[i], _me),
                  child: GestureDetector(
                    key: ValueKey('country-photo-${photos[i].key}'),
                    onTap: () => _onStripTap(photos[i]),
                    child: PlaceThumb(memory: photos[i].lead, size: 76, radius: 18, iconSize: 28),
                  ),
                ),
              ),
            ),
    );
  }

  /// Марки поездок в страну, новые первыми.
  Widget _stamps(TripShelf shelf, List<Trip> trips) {
    const width = 100.0;
    final scope = _tripScope();
    return SizedBox(
      // Штемпель выступает над маркой.
      height: TripStamp.heightOf(width) + 14,
      child: ListView.separated(
        key: const ValueKey('country-stamps'),
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.only(top: 12, right: 8),
        itemCount: trips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (_, i) => GestureDetector(
          key: ValueKey('country-stamp-${trips[i].id}'),
          onTap: () => _openTrip(trips[i].id),
          child: Hero(tag: 'trip-${trips[i].id}', child: scope.stamp(trips[i], shelf, width)),
        ),
      ),
    );
  }

  /// Мы сейчас: строка партнёра (если пара есть) и, пока я не делюсь,
  /// «Ты не делишься местом · Поделиться». Пусто — блока нет.
  List<Widget> _peopleRows(ColorScheme cs) {
    final sharing = LiveLocationService.instance.sharingEnabled.value;
    return [
      if (_hasPartner) _partnerBlock(cs),
      if (_hasPartner && !sharing) const SizedBox(height: 10),
      if (!sharing && _hasPartner) _shareMineRow(cs),
    ];
  }

  /// Я не делюсь местом: партнёр меня не видит — включить можно прямо здесь.
  Widget _shareMineRow(ColorScheme cs) {
    return _ActionRow(
      key: const ValueKey('live-share-mine'),
      color: cs.surfaceContainerHigh,
      lead: Icon(Icons.location_off_rounded, color: cs.onSurfaceVariant, size: 22),
      text: Text(
        trKey('wp.youNotSharing').replaceAll('{name}', widget.partnerName),
        style: AppFonts.onest(size: 14, weight: 500, color: cs.onSurfaceVariant, height: 1.25),
      ),
      action:
          // Светлая: главная кнопка панели — «Попросить» строкой выше.
          FilledButton.tonal(
            key: const ValueKey('live-share'),
            onPressed: _enabling ? null : _enableSharing,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: const StadiumBorder(),
              backgroundColor: cs.surface,
              foregroundColor: cs.primary,
              textStyle: AppFonts.onest(size: 14, weight: 600),
            ),
            child: Text(trKey('wp.share')),
          ),
    );
  }

  /// Партнёр: ждём первые секунды, потом — он на карте или строка «не
  /// делится местом».
  Widget _partnerBlock(ColorScheme cs) {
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
              ],
            );
  }

  Widget _routeButton(ColorScheme cs) {
    final s = LocaleService.current;
    return FilledButton.tonalIcon(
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
        );
  }

  /// Партнёр не делится местом: строка с его лицом и «Попросить» — не
  /// заглушка на весь экран.
  Widget _notSharingRow(ColorScheme cs) {
    // «Ты на карте» — только когда партнёр правда видит меня (показ включён),
    // а не когда своя точка есть лишь на этом экране.
    final sharing = LiveLocationService.instance.sharingEnabled.value;
    return _ActionRow(
      key: const ValueKey('live-not-sharing'),
      color: cs.surfaceContainerHigh,
      lead: AvatarFace(
        shape: _partnerShape,
        size: 40,
        avatarUrl: widget.partnerAvatarUrl,
        name: widget.partnerName,
        fill: cs.secondaryContainer,
        onFill: cs.onSecondaryContainer,
      ),
      text: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            trKey('wp.notSharing').replaceAll('{name}', widget.partnerName),
            style: AppFonts.onest(size: 15, weight: 600, color: cs.onSurface, height: 1.25),
          ),
          if (sharing)
            Text(
              trKey('wp.youSharing'),
              style: AppFonts.onest(size: 13, weight: 500, color: cs.onSurfaceVariant),
            ),
        ],
      ),
      action: FilledButton(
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
        // Узко (крупный шрифт, маленький экран) — итог строкой ниже, а не
        // многоточием рядом.
        LayoutBuilder(builder: (context, box) {
          final title = Text(trKey('wp.ourPlaces'),
              style: AppFonts.unbounded(size: 17, weight: 700, color: cs.onSurface));
          final sub = Text(counts, style: AppFonts.onest(size: 13.5, weight: 500, color: cs.onSurfaceVariant));
          if (box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 300) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, const SizedBox(height: 2), sub],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              // Заголовок своей ширины, итогу — всё остальное: при равных
              // весах заголовок недобирал свою половину, и итог не доходил до
              // края на 32 точки (замер 12.12.2026).
              title,
              const SizedBox(width: 10),
              Expanded(
                child: Text(counts,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: AppFonts.onest(size: 13.5, weight: 500, color: cs.onSurfaceVariant)),
              ),
            ],
          );
        }),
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

  /// «Наши точки»: чипы «Дом · Аня здесь» и «Отметить точку». Кто где —
  /// по последним точкам на этом экране; пуши считает сервер.
  /// Кто сейчас в точке: «Аня здесь», «Я здесь» или никто. По последним
  /// точкам на этом экране; пуши считает сервер.
  String? _whoInPoint(PairPoint p) {
    final partner = _partner?.latLng;
    if (partner != null && p.contains(partner)) {
      return trKey('wp.pointHere').replaceAll('{name}', widget.partnerName);
    }
    final me = _me;
    if (me != null && p.contains(me)) return trKey('wp.iAmHere');
    return null;
  }

  Widget _pointsBlock(ColorScheme cs) {
    final scaler = MediaQuery.textScalerOf(context);
    final titleStyle = AppFonts.unbounded(size: 17, weight: 700, color: cs.onSurface);
    final hintStyle = AppFonts.onest(size: 13.5, weight: 500, color: cs.onSurfaceVariant);
    final labelStyle = AppFonts.onest(size: 14, weight: 600);

    // Точки и последней — «Отметить точку». Подпись для замера — целиком,
    // с «· Аня здесь».
    final items = [
      for (final p in _points) (point: p, who: _whoInPoint(p)),
      (point: null, who: null),
    ];
    String labelOf(int i) {
      final it = items[i];
      final p = it.point;
      if (p == null) return trKey('wp.addPoint');
      return it.who == null ? p.name : '${p.name} · ${it.who}';
    }

    Widget chip(int i, Widget _) {
      final it = items[i];
      final p = it.point;
      if (p == null) {
        return _DashedChip(
          key: const ValueKey('point-add'),
          color: cs.primary.withValues(alpha: .45),
          fill: cs.surface,
          onTap: _openPoint,
          child: _chipRow(Icons.add_location_alt_rounded, cs.primary,
              Text(labelOf(i), maxLines: 1, style: labelStyle.copyWith(color: cs.primary))),
        );
      }
      final here = it.who != null;
      final fg = here ? cs.onPrimary : cs.onSurface;
      return Material(
        key: ValueKey('point-chip-${p.id}'),
        color: here ? cs.primary : cs.surfaceContainerHigh,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => _openPoint(edit: p),
          child: _chipRow(
            pointGlyph(p.icon),
            here ? fg : pointTone(p.icon, cs),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: p.name),
                if (here)
                  TextSpan(
                    text: ' · ${it.who}',
                    style: labelStyle.copyWith(fontWeight: FontWeight.w500, color: fg.withValues(alpha: .8)),
                  ),
              ]),
              maxLines: 1,
              style: labelStyle.copyWith(color: fg),
            ),
          ),
        ),
      );
    }

    return Column(
      key: const ValueKey('live-points'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Заголовок и подсказка в строку по краям, как в макете; не влезают
        // шрифтом телефона — подсказка строкой ниже.
        LayoutBuilder(builder: (context, box) {
          final title = Text(trKey('wp.points'), style: titleStyle);
          final hint = Text(trKey('wp.pointsHint'), style: hintStyle);
          final need = textWidth(trKey('wp.points'), titleStyle, scaler: scaler) +
              textWidth(trKey('wp.pointsHint'), hintStyle, scaler: scaler) +
              12;
          if (need > box.maxWidth) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, const SizedBox(height: 2), hint]);
          }
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [title, hint],
          );
        }),
        const SizedBox(height: 12),
        BalancedChips(
          count: items.length,
          label: labelOf,
          style: labelStyle,
          // Поля 10 + 14, значок 20 и зазор 8.
          extra: (_) => 52,
          chip: chip,
        ),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_rounded, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(trKey('wp.pointsNote').replaceAll('{name}', widget.partnerName),
                style: AppFonts.onest(size: 13, weight: 500, color: cs.onSurfaceVariant, height: 1.35)),
          ),
        ]),
      ],
    );
  }

  /// Содержимое чипа точки: значок и подпись, ужимается по ширине ряда
  /// (ширину раздаёт [BalancedChips]).
  Widget _chipRow(IconData icon, Color iconColor, Widget label) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 20, color: iconColor),
            const SizedBox(width: 8),
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: label)),
          ]),
        ),
      );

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
    final now = DateTime.now().millisecondsSinceEpoch;
    final age = point.ageAt(now);
    if (!age.needsCaption) return null;
    if (age.unit == LivePointAgeUnit.still) return stillCaption(age.sinceMs, nowMs: now);
    final s = LocaleService.current;
    final ago = switch (age.unit) {
      LivePointAgeUnit.minutes => s.minutesAgo(age.value),
      LivePointAgeUnit.hours => s.hoursAgo(age.value),
      _ => s.daysAgo(age.value),
    };
    return '${s.liveMapUpdated} $ago';
  }

  /// Метка бледнеет у устаревшей точки, но не у точки покоя: человек там.
  bool _isStale(LivePoint p) {
    if (p.updatedAt <= 0) return false;
    return p.ageAt(DateTime.now().millisecondsSinceEpoch).isStale;
  }
}

/// Положения панели: ручка с первой строкой, люди и счёт стран, всё.
enum _Snap { peek, head, full }

/// Строка панели: значок или лицо, текст и кнопка справа. Когда на строку
/// приходится меньше 300 точек на единицу шрифта (узкий экран, крупный
/// шрифт), кнопка уходит под текст вправо — текст не режется многоточием.
class _ActionRow extends StatelessWidget {
  const _ActionRow({super.key, required this.color, required this.lead, required this.text, required this.action});

  final Color color;
  final Widget lead;
  final Widget text;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(22)),
      child: LayoutBuilder(builder: (context, box) {
        final narrow = box.maxWidth / scale < 300;
        final head = Row(
          children: [
            lead,
            const SizedBox(width: 12),
            Expanded(child: text),
            if (!narrow) ...[const SizedBox(width: 8), action],
          ],
        );
        if (!narrow) return head;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            head,
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerRight, child: action),
          ],
        );
      }),
    );
  }
}

/// Кнопка поверх карты по макету «Б»: светлый контейнер темы, без теней.
/// [accent] — значок цветом темы (возврат на шар).
class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final ColorScheme cs;
  final bool squircle;
  final bool accent;

  const _RoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.cs,
    this.squircle = false,
    this.accent = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(squircle ? 18 : 24);
    return Tooltip(
      message: tooltip,
      child: Material(
        // Как плашка сверху: видна и на фоне за шаром, и на плитках карты.
        color: cs.surfaceContainerHigh,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: SizedBox(
            width: squircle ? 52 : 48,
            height: squircle ? 52 : 48,
            child: Icon(icon, color: accent ? cs.primary : cs.onSurface, size: 24),
          ),
        ),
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

/// «Отметить точку»: таблетка с пунктирной обводкой, как в макете.
class _DashedChip extends StatelessWidget {
  const _DashedChip({super.key, required this.color, required this.fill, required this.onTap, required this.child});

  final Color color;
  final Color fill;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
        foregroundPainter: _DashedStadiumPainter(color),
        child: Material(
          color: fill,
          shape: const StadiumBorder(),
          child: InkWell(customBorder: const StadiumBorder(), onTap: onTap, child: child),
        ),
      );
}

class _DashedStadiumPainter extends CustomPainter {
  _DashedStadiumPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(.75);
    final path = Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    // Штрих 5, просвет 4.
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, math.min(d + 5, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedStadiumPainter old) => old.color != color;
}
