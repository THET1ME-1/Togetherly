import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../theme/fonts.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/pb_auth_service.dart';
import '../../../services/pocketbase_service.dart';
import '../../../models/live_point_age.dart';
import '../../../services/live_location_service.dart';
import '../../../services/locale_service.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/profile_theme.dart';
import '../../../widgets/storage_image.dart';
import '../../live_map_screen.dart';
import '../../../services/map/map_tiles.dart';
import '../../../widgets/map/map_arc_layer.dart';
import '../../../utils/safe_text.dart';
import '../../../widgets/unfold/unfold_route.dart';
import '../../../dict_strings.dart' show trKey;
import '../../../l10n/where_places_text.dart';
import '../../../models/globe_math.dart';
import '../../../models/memory.dart';
import '../../../models/pair_places.dart';
import '../../../services/map/country_shapes.dart';
import '../../../services/memory_repository.dart';
import '../../../widgets/map/globe_view.dart';
import '../../../widgets/map/land_shapes.dart';
import '../../../widgets/map/place_marker.dart';

const String _kCollapsedKey = 'live_map_card_collapsed';
const Color _kPartnerColor = Color(0xFFFF5C8A);

/// Превью-карточка «Где мы» на главном экране (под блоком маскотов).
/// Прямоугольное превью карты с обеими аватарками; можно свернуть/развернуть
/// и открыть на весь экран. Масштаб превью подобран так, чтобы было видно
/// обоих.
class LiveMapCard extends StatefulWidget {
  final String pairId;
  final String partnerUid;
  final String partnerName;
  final String partnerAvatarUrl;
  final AppTheme theme;

  /// Пол партнёра из профиля — для примера пуша в форме точки.
  final String partnerGender;

  /// «Открыть воспоминание» в карточке места на большой карте.
  final ValueChanged<Memory>? onOpenMemory;

  const LiveMapCard({
    super.key,
    required this.pairId,
    required this.partnerUid,
    required this.partnerName,
    required this.partnerAvatarUrl,
    required this.theme,
    this.partnerGender = '',
    this.onOpenMemory,
  });

  /// Подмена ленты воспоминаний в тестах (вместо кэша [MemoryRepository]).
  @visibleForTesting
  static Stream<List<Memory>> Function(String pairId)? debugMemories;

  @override
  State<LiveMapCard> createState() => _LiveMapCardState();
}

class _LiveMapCardState extends State<LiveMapCard> {
  final MapController _mapController = MapController();

  StreamSubscription<LivePoint?>? _partnerSub;
  StreamSubscription<LivePoint?>? _meSub;

  LivePoint? _partner;
  LivePoint? _me;
  bool _collapsed = false;
  bool _mapReady = false;
  bool _prefsLoaded = false;

  String get _myUid => PocketBaseService().userId ?? '';
  String get _myAvatarUrl =>
      PbAuthService().currentProfile()?['avatarUrl'] as String? ?? '';

  // ── Наши места (макет «Б», карточка главной) ─────────────────────────────
  StreamSubscription<List<Memory>>? _memSub;
  List<Memory> _places = const [];
  PlacesSummary _summary = PlacesSummary.empty;
  CountryShapes? _countries;
  List<LandRing>? _land;

  /// Партнёр не делится местом, а места есть — карточка показывает полшара с
  /// ними, а не пустую карту с одной точкой.
  bool get _showPlaces => _partner == null && _places.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _subscribe();
    _subscribePlaces();
    LiveLocationService.instance.sharingEnabled.addListener(_onSharingChanged);
  }

  void _subscribePlaces() {
    _memSub?.cancel();
    if (widget.pairId.isEmpty) return;
    // С главной PIN не вводится: секретных на карте нет.
    final source = LiveMapCard.debugMemories ?? MemoryRepository.instance.watch;
    _memSub = source(widget.pairId).listen((all) {
      final places = mappableMemories(all);
      if (!mounted) return;
      setState(() {
        _places = places;
        _summary = _summarize(places);
      });
    }, onError: (Object e) => debugPrint('LiveMapCard memories: $e'));
    CountryShapes.load().then((c) {
      if (!mounted) return;
      setState(() {
        _countries = c;
        _summary = _summarize(_places);
      });
    }).catchError((Object e) => debugPrint('LiveMapCard countries: $e'));
    LandShapes.coarse().then((l) {
      if (mounted) setState(() => _land = l);
    }).catchError((Object e) => debugPrint('LiveMapCard land: $e'));
  }

  PlacesSummary _summarize(List<Memory> places) =>
      summarizePlaces(places, countryOf: (lat, lng) => _countries?.countryOf(lat, lng));

  @override
  void didUpdateWidget(covariant LiveMapCard old) {
    super.didUpdateWidget(old);
    if (old.pairId != widget.pairId || old.partnerUid != widget.partnerUid) {
      _subscribe();
    }
    if (old.pairId != widget.pairId) _subscribePlaces();
  }

  @override
  void dispose() {
    _partnerSub?.cancel();
    _meSub?.cancel();
    _memSub?.cancel();
    LiveLocationService.instance.sharingEnabled
        .removeListener(_onSharingChanged);
    super.dispose();
  }

  void _onSharingChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          _collapsed = prefs.getBool(_kCollapsedKey) ?? false;
          _prefsLoaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _prefsLoaded = true);
    }
  }

  void _subscribe() {
    _partnerSub?.cancel();
    _meSub?.cancel();
    final svc = LiveLocationService.instance;
    _partnerSub = svc.watchPartner(widget.pairId, widget.partnerUid).listen((p) {
      if (!mounted) return;
      setState(() => _partner = p);
      _fitBoth();
    });
    if (_myUid.isNotEmpty) {
      _meSub = svc.watchSelf(widget.pairId, widget.partnerUid).listen((p) {
        if (!mounted) return;
        setState(() => _me = p);
        _fitBoth();
      });
    }
  }

  Future<void> _toggleCollapsed() async {
    setState(() => _collapsed = !_collapsed);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kCollapsedKey, _collapsed);
    } catch (_) {}
    if (!_collapsed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitBoth());
    }
  }

  void _fitBoth() {
    if (!_mapReady || _collapsed) return;
    final me = _me?.latLng;
    final partner = _partner?.latLng;
    final pts = [?me, ?partner];
    if (pts.isEmpty) return;
    try {
      if (pts.length == 1) {
        _mapController.move(pts.first, 15);
      } else {
        _mapController.fitCamera(
          CameraFit.coordinates(
            coordinates: pts,
            padding: const EdgeInsets.all(46),
            maxZoom: 16,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _enableSharing() async {
    final ok = await LiveLocationService.instance.setSharingEnabled(
      true,
      pairId: widget.pairId,
      partnerUid: widget.partnerUid,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(LocaleService.current.liveMapPermissionDenied)),
      );
    }
  }

  Future<void> _disableSharing() async {
    await LiveLocationService.instance.setSharingEnabled(
      false,
      pairId: widget.pairId,
      partnerUid: widget.partnerUid,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(LocaleService.current.liveMapStopped)),
      );
    }
  }

  /// Карточка как источник перехода к большой карте.
  final GlobalKey<UnfoldSourceState> _source = GlobalKey<UnfoldSourceState>();

  void _openFull() {
    final both = _bothCenter();
    Navigator.of(context).push(
      unfoldFrom<void>(
        _source.currentState,
        (_) => LiveMapScreen(
          pairId: widget.pairId,
          partnerUid: widget.partnerUid,
          partnerName: widget.partnerName,
          partnerAvatarUrl: widget.partnerAvatarUrl,
          myAvatarUrl: _myAvatarUrl,
          theme: widget.theme,
          partnerGender: widget.partnerGender,
          initialCenter: both,
          initialZoom: both == null ? 13 : 14,
          onOpenMemory: widget.onOpenMemory,
        ),
      ),
    );
  }

  LatLng? _bothCenter() {
    final me = _me?.latLng;
    final partner = _partner?.latLng;
    if (me != null && partner != null) {
      return LatLng(
        (me.latitude + partner.latitude) / 2,
        (me.longitude + partner.longitude) / 2,
      );
    }
    return me ?? partner;
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (!_prefsLoaded) return const SizedBox.shrink();
    final t = widget.theme;
    final cs = ProfileTheme.themeFor(t).colorScheme;
    // Большая карта вырастает из этой карточки и складывается обратно в неё.
    // Отступ сверху снаружи: расти надо из самой карточки.
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: UnfoldSource(
        key: _source,
        fill: cs.surfaceContainerHigh,
        radius: 28,
        builder: (_, _) => Container(
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _header(t),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                alignment: Alignment.topCenter,
                child: _collapsed
                    ? const SizedBox(width: double.infinity)
                    : _preview(t),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(AppTheme t) {
    final cs = ProfileTheme.themeFor(t).colorScheme;
    return InkWell(
      onTap: _toggleCollapsed,
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.location_on_rounded,
                  color: cs.onPrimaryContainer, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    LocaleService.current.liveMapTitle,
                    style: TextStyle(
                      fontFamily: ProfileTheme.displayFont,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  // «12 мест · 4 страны» — видно и в свёрнутой карточке.
                  if (_summary.places > 0)
                    Text(
                      [
                        wpCount('places', _summary.places),
                        if (_summary.countries > 0) wpCount('countries', _summary.countries),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.onest(size: 13, weight: 500, color: cs.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            if (!_collapsed)
              GestureDetector(
                onTap: _openFull,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.open_in_full_rounded,
                      color: cs.primary, size: 20),
                ),
              ),
            AnimatedRotation(
              turns: _collapsed ? 0.5 : 0,
              duration: const Duration(milliseconds: 250),
              child: Icon(Icons.keyboard_arrow_up_rounded,
                  color: cs.onSurfaceVariant, size: 24),
            ),
          ],
        ),
      ),
    );
  }

  /// Полшара с местами из-под низа, крупно число мест, «Наши места» и
  /// «Поделиться своим» или «Выключить» — кнопки поровну на всю ширину.
  Widget _placesPreview(AppTheme t) {
    final cs = ProfileTheme.themeFor(t).colorScheme;
    final sharing = LiveLocationService.instance.sharingEnabled.value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: SizedBox(
              height: 176,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _openFull,
                child: Stack(
                  children: [
                    Positioned.fill(child: ColoredBox(color: cs.surfaceContainer)),
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: LayoutBuilder(
                          builder: (_, box) => _PlacesGlobe(
                            size: box.biggest,
                            places: _places,
                            land: _land ?? const [],
                            theme: t,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      top: 14,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${_summary.places}',
                                style: AppFonts.unbounded(size: 26, weight: 700, color: cs.onSurface, height: 1)),
                            const SizedBox(height: 4),
                            Text(trKey('wp.onMap'),
                                maxLines: 2,
                                style: AppFonts.onest(size: 13.5, weight: 500, color: cs.onSurfaceVariant)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('map-card-places'),
                    onPressed: _openFull,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44), shape: const StadiumBorder()),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(trKey('wp.ourPlaces'), maxLines: 1)),
                  ),
                ),
                const SizedBox(width: 8),
                // Не делюсь — «Поделиться своим»; делюсь — «Выключить», как
                // у карты в обычном виде.
                Expanded(
                  child: FilledButton.tonal(
                    key: ValueKey(sharing ? 'map-card-stop' : 'map-card-share'),
                    onPressed: sharing ? _disableSharing : _enableSharing,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      shape: const StadiumBorder(),
                      backgroundColor: cs.surface,
                      foregroundColor: cs.onSurface,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(sharing ? LocaleService.current.liveMapStopCta : trKey('wp.shareMine'), maxLines: 1),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _preview(AppTheme t) {
    if (_showPlaces) return _placesPreview(t);
    final me = _me?.latLng;
    final partner = _partner?.latLng;
    final sharing = LiveLocationService.instance.sharingEnabled.value;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 180,
          width: double.infinity,
          child: Stack(
            children: [
              // Карта живёт на главной постоянно и перерисовывается на каждом
              // обновлении геопозиции. Без своей границы её перерисовка метила
              // грязным весь экран — фон, карточки, ленту заданий.
              RepaintBoundary(
                child: FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter:
                      partner ?? me ?? const LatLng(47.0105, 28.8638),
                  initialZoom: 13,
                  backgroundColor: mapBackground(t),
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.none,
                  ),
                  onTap: (_, _) => _openFull(),
                  onMapReady: () {
                    _mapReady = true;
                    _fitBoth();
                  },
                ),
                children: [
                  // Та же подложка, что на полном экране: векторная, в цветах
                  // темы. Прежний TileLayer ходил на tile.openstreetmap.org.
                  ThemedMapLayer(theme: t),
                  if (me != null && partner != null)
                    MapArcLayer(
                      from: me,
                      to: partner,
                      palette: MapTiles.paletteOf(t),
                    ),
                  MarkerLayer(
                    markers: [
                      if (partner != null)
                        Marker(
                          point: partner,
                          width: 40,
                          height: 40,
                          child: _MiniAvatar(
                            url: widget.partnerAvatarUrl,
                            name: widget.partnerName,
                            ring: _kPartnerColor,
                          ),
                        ),
                      if (me != null)
                        Marker(
                          point: me,
                          width: 40,
                          height: 40,
                          child: _MiniAvatar(
                            url: _myAvatarUrl,
                            name: LocaleService.current.liveMapYou,
                            ring: t.primary,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),

              // Дистанция.
              if (me != null && partner != null)
                Positioned(
                  left: 10,
                  top: 10,
                  child: _distancePill(t, me, partner),
                ),

              // CTA включения шеринга поверх превью.
              if (!sharing) _enableOverlay(t),

              // Кнопка выключения шеринга (когда включён).
              if (sharing)
                Positioned(
                  right: 10,
                  top: 10,
                  child: _stopChip(t),
                ),

              // Давность точки партнёра. Точка не удаляется, когда человек
              // закрыл приложение, поэтому без подписи метка двухдневной
              // свежести выглядит живой — жалоба «партнёр не заходил два дня,
              // метка не сдвинулась» (18.08.2026).
              if (sharing && partner != null && _partnerAge() != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 10,
                  child: Center(child: _hintChip(t, _partnerAge()!)),
                ),

              // Ждём партнёра (шеринг включён, но точки партнёра нет).
              if (sharing && partner == null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 10,
                  child: Center(child: _hintChip(t, LocaleService.current.liveMapWaitingPartner)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// «обновлено 2 д. назад» — или null, пока точка свежая и подписывать нечего.
  String? _partnerAge() {
    final point = _partner;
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

  Widget _distancePill(AppTheme t, LatLng me, LatLng partner) {
    final meters = LiveLocationService.distanceMeters(me, partner);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: t.cardSurface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.favorite_rounded, size: 14, color: _kPartnerColor),
          const SizedBox(width: 6),
          Text(
            LiveLocationService.formatDistance(meters),
            style: AppFonts.onest(size: 13, weight: 800, color: t.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _hintChip(AppTheme t, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: t.cardSurface.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: AppFonts.onest(size: 12, color: t.textSecondary),
      ),
    );
  }

  Widget _enableOverlay(AppTheme t) {
    final cs = ProfileTheme.themeFor(t).colorScheme;
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.32),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        // Высота карточки задана картой, а содержимое приглашения растёт
        // вместе с системным шрифтом: при 1.3 на 320 dp кнопка «Показывать
        // мою геопозицию» вылезала на три пикселя и рисовала полосу поверх
        // карты. Прокрутка внутри оверлея дешевле, чем резать подсказку.
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.location_on_rounded, color: Colors.white, size: 30),
            const SizedBox(height: 8),
            Text(
              LocaleService.current.liveMapEnableHint,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: ProfileTheme.bodyFont,
                fontSize: 13,
                color: Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _enableSharing,
              style: FilledButton.styleFrom(
                backgroundColor: cs.primary,
                foregroundColor: cs.onPrimary,
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: Text(
                LocaleService.current.liveMapEnableCta,
                style: const TextStyle(
                  fontFamily: ProfileTheme.bodyFont,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }

  Widget _stopChip(AppTheme t) {
    final cs = ProfileTheme.themeFor(t).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _disableSharing,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.location_off_rounded,
                  size: 14, color: cs.onSurfaceVariant),
              const SizedBox(width: 5),
              Text(
                LocaleService.current.liveMapStopCta,
                style: TextStyle(
                  fontFamily: ProfileTheme.bodyFont,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Полшара с местами ───────────────────────────────────────────────────────

/// Шар из-под правого нижнего угла: тот же [GlobePainter], что на большой
/// карте, середина — посередине мест; метки-плитки мельче, стопки по 36 точек.
class _PlacesGlobe extends StatelessWidget {
  const _PlacesGlobe({required this.size, required this.places, required this.land, required this.theme});

  final Size size;
  final List<Memory> places;
  final List<LandRing> land;
  final AppTheme theme;

  @override
  Widget build(BuildContext context) {
    var x = 0.0, y = 0.0, z = 0.0;
    for (final m in places) {
      final v = Vec3.fromLatLng(m.latitude!, m.longitude!);
      x += v.x;
      y += v.y;
      z += v.z;
    }
    final n = math.sqrt(x * x + y * y + z * z);
    final placesLat = n < 1e-9 ? 47.0 : math.asin(z / n) * 180 / math.pi;
    final lon = n < 1e-9 ? 28.0 : math.atan2(y, x) * 180 / math.pi;
    final radius = size.width * .42;
    final center = Offset(size.width * .66, size.height * .97);
    // Шар выглядывает из-под низа, а места — на видимой половине: середина
    // вида уходит южнее мест ровно настолько, чтобы они встали на середину
    // высоты карточки.
    final lift = math.asin(((center.dy - size.height * .5) / radius).clamp(0.0, .9)) * 180 / math.pi;
    final lat = (placesLat - lift).clamp(-80.0, 80.0);
    final scene = GlobeScene.globe(GlobeFrame(lat: lat, lon: lon, radius: radius, center: center, tilt: 0));
    final clusters = clusterPlaces(places, meters: globeMetersPerPx(radius) * 36);
    const tile = 32.0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: GlobePainter(scene: scene, land: land, palette: MapTiles.paletteOf(theme), arc: const []),
          ),
        ),
        for (final c in clusters)
          if (scene.toScreen(c.center) case final at?)
            Positioned(
              left: at.dx - tile / 2,
              top: at.dy - tile / 2,
              child: _MiniPlace(cluster: c, size: tile),
            ),
      ],
    );
  }
}

class _MiniPlace extends StatelessWidget {
  const _MiniPlace({required this.cluster, required this.size});

  final PlaceCluster cluster;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(11)),
            child: PlaceThumb(memory: cluster.lead, size: size - 5, radius: 8.5),
          ),
          if (cluster.count > 1)
            Positioned(
              right: -9,
              top: -9,
              child: Container(
                constraints: const BoxConstraints(minWidth: 20),
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: cs.primary,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: cs.surface, width: 2),
                ),
                child: Text('${cluster.count}',
                    style: AppFonts.onest(size: 11, weight: 700, color: cs.onPrimary, height: 1)),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Компактная аватарка для превью ──────────────────────────────────────────
class _MiniAvatar extends StatelessWidget {
  final String url;
  final String name;
  final Color ring;

  const _MiniAvatar({required this.url, required this.name, required this.ring});

  @override
  Widget build(BuildContext context) {
    final initial = name.firstGraphemeUpper('♥');
    final fallback = Container(
      color: ring.withValues(alpha: 0.18),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
            color: ring, fontWeight: FontWeight.w800, fontSize: 14),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: 2.5),
      ),
      child: ClipOval(
        child: Container(
          color: Colors.white,
          child: url.isEmpty
              ? fallback
              : StorageImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  memCacheWidth: 120,
                  memCacheHeight: 120,
                  errorWidget: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}
