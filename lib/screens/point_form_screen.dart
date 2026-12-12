import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;

import '../dict_strings.dart' show trKey;
import '../l10n/point_push_text.dart';
import '../models/pair_point.dart';
import '../services/locale_service.dart';
import '../services/map/map_tiles.dart';
import '../services/offline/pb_id.dart';
import '../services/pair_point_repository.dart';
import '../services/pocketbase_service.dart';
import '../theme/app_theme.dart';
import '../theme/fonts.dart';
import '../theme/profile_theme.dart';
import '../widgets/common/app_dialog.dart';
import '../widgets/common/balanced_chips.dart';
import '../widgets/common/fit_text.dart';
import '../widgets/map/point_pin.dart';

/// Новая точка или правка (TOG-7, макет «Наши точки»,
/// https://claude.ai/artifact/AqjFKkUzQ6g6PbSy9h5tg5).
///
/// Карта на весь экран (владелец 12.12.2026 по сборке 283: «А можно было
/// нормальную карту сделать? … сделал бы тоже фигню, чтобы свернуть и
/// вытянуть»): наверху закрыть, поиск и удалить, посередине видимой карты
/// капля — точка под её остриём. Снизу панель настроек, тянется и сворачивается
/// как на совместной карте; «Сохранить точку» всегда на виду. Тянешь панель —
/// карта подстраивается, точка под каплей не уезжает.
///
/// Всё выбирает человек сам: название, зону, чей приход, сообщать ли о
/// приходе и уходе.
Future<void> openPointForm(
  BuildContext context, {
  required String groupId,
  required String partnerUid,
  required String partnerName,
  String partnerGender = '',
  required AppTheme theme,
  PairPoint? edit,
  LatLng? start,
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/pair_point'),
      builder: (_) => PointFormScreen(
        groupId: groupId,
        partnerUid: partnerUid,
        partnerName: partnerName,
        partnerGender: partnerGender,
        theme: theme,
        edit: edit,
        start: start,
      ),
    ));

class PointFormScreen extends StatefulWidget {
  const PointFormScreen({
    super.key,
    required this.groupId,
    required this.partnerUid,
    required this.partnerName,
    this.partnerGender = '',
    required this.theme,
    this.edit,
    this.start,
  });

  final String groupId;
  final String partnerUid;
  final String partnerName;

  /// Пол партнёра из профиля (`female`/`male`) — для примера пуша.
  final String partnerGender;
  final AppTheme theme;
  final PairPoint? edit;
  final LatLng? start;

  /// Без подложки карты — для тестов (её отрисовщик живёт в фоновом изоляте).
  @visibleForTesting
  static bool debugNoTiles = false;

  /// Подмена сохранения в тестах.
  @visibleForTesting
  static Future<void> Function(PairPoint point)? debugSave;

  @override
  State<PointFormScreen> createState() => _PointFormScreenState();
}

class _PointFormScreenState extends State<PointFormScreen> with SingleTickerProviderStateMixin {
  static const _fallback = LatLng(47.0105, 28.8638);
  static const double _pinSize = 48;

  final _map = MapController();
  final _search = TextEditingController();
  final _name = TextEditingController();
  late LatLng _center = widget.edit?.at ?? widget.start ?? _fallback;
  late String _icon = widget.edit?.icon ?? kPointPresets.first.icon;
  late double _radius = widget.edit?.radius ?? 200;
  late String _who = widget.edit?.who ?? 'both';
  late bool _arrive = widget.edit?.arrive ?? true;
  late bool _leave = widget.edit?.leave ?? false;
  List<({LatLng at, String title})> _found = const [];
  Timer? _searchDebounce;
  bool _saving = false;
  bool _mapReady = false;

  // ── Панель тянется ──────────────────────────────────────────────────────
  /// 0 — панель целиком, 1 — свёрнута до ручки и названий. Начинаем свёрнутой:
  /// сперва человек выбирает место, карте нужен весь экран.
  late final AnimationController _fold = AnimationController(vsync: this, value: 1)..addListener(_keepPoint);
  double _panelH = 0;
  double _peekH = 0;
  double _saveH = 0;
  Size _size = Size.zero;
  double _topH = 0;

  /// Клавиатура: панель и «Сохранить» встают над ней.
  double _kb = 0;

  String get _myUid => PocketBaseService().userId ?? '';

  @override
  void initState() {
    super.initState();
    _name.text = widget.edit?.name ?? trKey(kPointPresets.first.key);
    _name.addListener(() => setState(() {}));
    if (widget.edit == null && widget.start == null) _locate();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    _name.dispose();
    _fold.dispose();
    super.dispose();
  }

  // ── Где капля ───────────────────────────────────────────────────────────

  /// Сколько видно панели сейчас.
  double get _panelVisible => _panelH - _fold.value * math.max(0, _panelH - _peekH);

  /// Остриё капли — середина видимой карты между верхней строкой и панелью.
  double get _pinY {
    final panelTop = _size.height - _kb - _saveH - _panelVisible;
    return (_topH + panelTop) / 2;
  }

  /// Точка под остриём не должна уезжать: двигаем карту под каплю.
  void _keepPoint() {
    if (!_mapReady || _size.isEmpty) return;
    try {
      _map.move(_center, _map.camera.zoom, offset: Offset(0, _pinY - _size.height / 2));
    } catch (_) {}
  }

  void _onCamera(MapCamera cam, bool gesture) {
    if (!gesture || _size.isEmpty) return;
    setState(() => _center = cam.screenOffsetToLatLng(Offset(_size.width / 2, _pinY)));
  }

  /// Где человек сейчас. Разрешение спрашиваем только по кнопке «Я здесь».
  Future<void> _locate({bool tapped = false}) async {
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
    setState(() => _center = p);
    if (!_mapReady) return;
    try {
      _map.move(p, math.max(_map.camera.zoom, 16), offset: Offset(0, _pinY - _size.height / 2));
    } catch (_) {}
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
          Uri.https('nominatim.openstreetmap.org', '/search', {
            'q': t,
            'format': 'json',
            'limit': '5',
            'lat': '${_center.latitude}',
            'lon': '${_center.longitude}',
          }),
          headers: {...MapTiles.headers, 'Accept-Language': LocaleService.instance.language.code},
        ).timeout(const Duration(seconds: 8));
        if (r.statusCode != 200 || !mounted) return;
        final list = jsonDecode(utf8.decode(r.bodyBytes)) as List;
        setState(() => _found = [
              for (final d in list)
                if (d is Map)
                  (
                    at: LatLng(double.tryParse('${d['lat']}') ?? 0, double.tryParse('${d['lon']}') ?? 0),
                    title: '${d['display_name']}',
                  ),
            ]);
      } catch (_) {}
    });
  }

  // ── Панель ──────────────────────────────────────────────────────────────

  void _onFoldDrag(DragUpdateDetails d) {
    final range = math.max(0.0, _panelH - _peekH);
    if (range <= 0) return;
    _fold.value = (_fold.value + d.delta.dy / range).clamp(0.0, 1.0);
  }

  /// Отпустили: быстрый жест решает направление, медленный — ближняя сторона.
  void _onFoldEnd(DragEndDetails d) {
    final range = math.max(0.0, _panelH - _peekH);
    if (range <= 0) return;
    final v = d.primaryVelocity ?? 0;
    _foldTo(v > 400 ? true : (v < -400 ? false : _fold.value > .5), velocity: v / range);
  }

  void _foldTo(bool fold, {double velocity = 0}) {
    final target = fold ? 1.0 : 0.0;
    if ((_fold.value - target).abs() > .02) HapticFeedback.selectionClick();
    if (MediaQuery.disableAnimationsOf(context)) {
      _fold.value = target;
      return;
    }
    _fold.animateWith(SpringSimulation(
      SpringDescription.withDampingRatio(mass: 1, stiffness: 420, ratio: 1),
      _fold.value,
      target,
      velocity,
    ));
  }

  // ── Выбор ───────────────────────────────────────────────────────────────

  /// Выбранная кнопка — по значку: готовое название можно переименовать,
  /// кнопка остаётся своей; булавка — «Своё».
  bool get _custom => !kPointPresets.any((p) => p.icon == _icon);

  /// Готовое название: значок и подпись, подпись можно переименовать.
  void _pickPreset(PointPreset p) {
    HapticFeedback.selectionClick();
    setState(() => _icon = p.icon);
    _name.text = trKey(p.key);
  }

  /// «Своё»: поле названия пустое, значок — булавка.
  void _pickCustom() {
    HapticFeedback.selectionClick();
    setState(() => _icon = 'location_on');
    _name.clear();
    _foldTo(false);
  }

  bool get _canSave => _name.text.trim().isNotEmpty && !_saving;

  /// Каким придёт пуш: «Аня пришла: Дом». Считается только мой приход —
  /// пуш получит партнёр, так и пишем.
  String _example(String kind) {
    if (_who == _myUid && _myUid.isNotEmpty) {
      return trKey('wp.partnerGetsPush').replaceAll('{name}', widget.partnerName);
    }
    final point = _name.text.trim();
    return pointPushTitle(
      leave: kind == 'leave',
      gender: widget.partnerGender,
      name: widget.partnerName,
      point: point.isEmpty ? '…' : point,
    );
  }

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() => _saving = true);
    HapticFeedback.lightImpact();
    final e = widget.edit;
    final point = (e ??
            PairPoint(
              id: newPbId(),
              groupId: widget.groupId,
              authorUid: _myUid,
              name: '',
              icon: _icon,
              lat: 0,
              lng: 0,
            ))
        .copyWith(
      name: _name.text.trim(),
      icon: _icon,
      lat: _center.latitude,
      lng: _center.longitude,
      radius: _radius,
      who: _who,
      arrive: _arrive,
      leave: _leave,
    );
    await (PointFormScreen.debugSave ?? (p) => PairPointRepository.instance.save(widget.groupId, p))(point);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final e = widget.edit;
    if (e == null) return;
    final ok = await AppDialog.confirm(
      context,
      title: trKey('wp.deletePoint'),
      message: trKey('wp.deleteAsk').replaceAll('{point}', e.name),
      confirmLabel: trKey('wp.deletePoint'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    HapticFeedback.mediumImpact();
    await PairPointRepository.instance.remove(e.id);
    if (mounted) Navigator.of(context).pop();
  }

  // ── Экран ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final cs = ProfileTheme.schemeFor(widget.theme);
    final media = MediaQuery.of(context);
    return Theme(
      data: ProfileTheme.data(cs),
      child: Scaffold(
        backgroundColor: cs.surface,
        resizeToAvoidBottomInset: false,
        body: LayoutBuilder(builder: (context, box) {
          _size = box.biggest;
          _topH = media.padding.top + 8 + 48 + 8;
          _kb = media.viewInsets.bottom;
          return Stack(children: [
            Positioned.fill(child: _mapLayer(cs)),
            // Капля и «Я здесь» ездят вместе с панелью.
            AnimatedBuilder(
              animation: _fold,
              builder: (_, _) => Stack(children: [
                Positioned(
                  left: _size.width / 2 - _pinSize / 2,
                  top: _pinY - PointPin.heightFor(_pinSize),
                  child: IgnorePointer(
                    child: PointPin(icon: pointGlyph(_icon), color: pointTone(_icon, cs), ring: Colors.white),
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: _kb + _saveH + _panelVisible + 12,
                  child: _roundPill(
                    cs,
                    key: const ValueKey('point-here'),
                    icon: Icons.my_location_rounded,
                    label: trKey('wp.iAmHere'),
                    onTap: () => _locate(tapped: true),
                  ),
                ),
              ]),
            ),
            _topBar(cs, media),
            // Панель настроек: свёрнутая уезжает вниз, под строку «Сохранить».
            Positioned(
              left: 0,
              right: 0,
              bottom: _kb + _saveH,
              child: _Measure(
                onChange: (s) {
                  if ((s.height - _panelH).abs() > .5) {
                    setState(() => _panelH = s.height);
                    WidgetsBinding.instance.addPostFrameCallback((_) => _keepPoint());
                  }
                },
                child: AnimatedBuilder(
                  animation: _fold,
                  builder: (_, child) => Transform.translate(
                    offset: Offset(0, _fold.value * math.max(0, _panelH - _peekH)),
                    child: child,
                  ),
                  child: _panel(cs, media),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: _kb,
              child: _Measure(
                onChange: (s) {
                  if ((s.height - _saveH).abs() > .5) setState(() => _saveH = s.height);
                },
                child: Container(
                  color: cs.surfaceContainer,
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 12 + (_kb > 0 ? 0 : media.padding.bottom)),
                  child: FilledButton(
                    key: const ValueKey('point-save'),
                    onPressed: _canSave ? _save : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      shape: const StadiumBorder(),
                      textStyle: AppFonts.onest(size: 16, weight: 600),
                    ),
                    child: Text(trKey('wp.savePoint')),
                  ),
                ),
              ),
            ),
          ]);
        }),
      ),
    );
  }

  Widget _mapLayer(ColorScheme cs) => FlutterMap(
        mapController: _map,
        options: MapOptions(
          initialCenter: _center,
          initialZoom: 16,
          backgroundColor: MapTiles.paletteOf(widget.theme).land,
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
          ),
          onMapReady: () {
            _mapReady = true;
            WidgetsBinding.instance.addPostFrameCallback((_) => _keepPoint());
          },
          onPositionChanged: _onCamera,
        ),
        children: [
          if (!PointFormScreen.debugNoTiles) ThemedMapLayer(theme: widget.theme),
          PointZoneLayer(
            zones: [PointZone(_center, _radius, pointTone(_icon, cs))],
            fill: .12,
            stroke: .6,
          ),
        ],
      );

  Widget _roundPill(ColorScheme cs,
          {required Key key, required IconData icon, required String label, required VoidCallback onTap}) =>
      Material(
        color: cs.surfaceContainerHigh,
        shape: const StadiumBorder(),
        child: InkWell(
          key: key,
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 20, color: cs.onSurface),
              const SizedBox(width: 6),
              Text(label, style: AppFonts.onest(size: 14, weight: 600, color: cs.onSurface)),
            ]),
          ),
        ),
      );

  Widget _roundButton(ColorScheme cs, {required Key key, required IconData icon, required String tip,
          required VoidCallback onTap, Color? color}) =>
      Material(
        color: cs.surfaceContainerHigh,
        shape: const CircleBorder(),
        child: IconButton(
          key: key,
          tooltip: tip,
          onPressed: onTap,
          icon: Icon(icon, color: color ?? cs.onSurface),
        ),
      );

  /// Наверху: закрыть, поиск адреса, удалить (у правки); под ними — найденное
  /// или подсказка «Двигай карту».
  Widget _topBar(ColorScheme cs, MediaQueryData media) => Positioned(
        left: 16,
        right: 16,
        top: media.padding.top + 8,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            _roundButton(cs,
                key: const ValueKey('point-close'),
                icon: Icons.close_rounded,
                tip: MaterialLocalizations.of(context).closeButtonTooltip,
                onTap: () => Navigator.of(context).pop()),
            const SizedBox(width: 10),
            Expanded(
              child: Material(
                color: cs.surfaceContainerHigh,
                shape: const StadiumBorder(),
                child: SizedBox(
                  height: 48,
                  child: TextField(
                    key: const ValueKey('point-search'),
                    controller: _search,
                    onChanged: _onSearch,
                    textAlignVertical: TextAlignVertical.center,
                    style: AppFonts.onest(size: 15, color: cs.onSurface),
                    decoration: InputDecoration(
                      hintText: trKey('wp.searchAddr'),
                      prefixIcon: const Icon(Icons.search_rounded),
                      border: InputBorder.none,
                      isCollapsed: true,
                    ),
                  ),
                ),
              ),
            ),
            if (widget.edit != null) ...[
              const SizedBox(width: 10),
              _roundButton(cs,
                  key: const ValueKey('point-delete'),
                  icon: Icons.delete_outline_rounded,
                  tip: trKey('wp.deletePoint'),
                  color: cs.error,
                  onTap: _delete),
            ],
          ]),
          const SizedBox(height: 8),
          if (_found.isNotEmpty)
            Material(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final f in _found.take(5))
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.place_rounded),
                    title: Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () {
                      FocusScope.of(context).unfocus();
                      _search.clear();
                      setState(() => _found = const []);
                      _moveTo(f.at);
                    },
                  ),
              ]),
            )
          else
            Center(
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHigh.withValues(alpha: .92),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(trKey('wp.moveMap'),
                      style: AppFonts.onest(size: 12.5, weight: 500, color: cs.onSurfaceVariant)),
                ),
              ),
            ),
        ]),
      );

  Widget _panel(ColorScheme cs, MediaQueryData media) {
    final text = AppFonts.onest(size: 15, weight: 600, color: cs.onSurface);
    final sub = AppFonts.onest(size: 13, weight: 500, color: cs.onSurfaceVariant);
    final scaler = MediaQuery.textScalerOf(context);

    // Готовые названия и «Своё» — по правилу Kadr ([BalancedChips]).
    final custom = _custom;
    final presets = [
      for (final p in kPointPresets)
        (key: 'point-preset-${p.icon}', label: trKey(p.key), glyph: p.glyph,
            on: _icon == p.icon, tap: () => _pickPreset(p)),
      (key: 'point-custom', label: trKey('wp.ptCustom'), glyph: Icons.edit_rounded, on: custom, tap: _pickCustom),
    ];
    final presetRow = BalancedChips(
      count: presets.length,
      label: (i) => presets[i].label,
      style: AppFonts.onest(size: 14, weight: 600),
      // Поля 10 + 14, значок 19 и зазор 6.
      extra: (_) => 49,
      chip: (i, label) {
        final p = presets[i];
        final fg = p.on ? cs.onPrimary : cs.onSurface;
        return Material(
          key: ValueKey(p.key),
          color: p.on ? cs.primary : cs.surfaceContainerHigh,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: p.tap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 14, 9),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(p.glyph, size: 19, color: fg),
                  const SizedBox(width: 6),
                  Flexible(child: DefaultTextStyle.merge(style: TextStyle(color: fg), child: label)),
                ]),
              ),
            ),
          ),
        );
      },
    );

    final segStyle = AppFonts.onest(size: 13, weight: 600);
    double segWidth(String label) => textWidth(label, segStyle, scaler: scaler) + 20;

    // Переключатель: рядом с подписью — своей ширины; под подписью — во всю
    // ширину, сегменты по длине подписей (как в Kadr).
    Widget segmented<T>(List<(T, String)> items, T value, ValueChanged<T> onPick, String keyPrefix,
            {required bool full}) =>
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(18)),
          child: Row(mainAxisSize: full ? MainAxisSize.max : MainAxisSize.min, children: [
            for (final (v, label) in items)
              Expanded(
                flex: (segWidth(label) * 100).round(),
                child: GestureDetector(
                  key: ValueKey('$keyPrefix-$v'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onPick(v);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: v == value ? cs.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: FitText(label,
                        textAlign: TextAlign.center,
                        minScale: .85,
                        style: segStyle.copyWith(color: v == value ? cs.primary : cs.onSurface)),
                  ),
                ),
              ),
          ]),
        );

    Widget row(IconData icon, Widget title, Widget trailing) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Icon(icon, color: cs.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(child: title),
            const SizedBox(width: 8),
            trailing,
          ]),
        );

    // Подпись и переключатель меряются шрифтом телефона: влезают рядом —
    // рядом; нет — переключатель под подписью во всю ширину.
    Widget choiceRow<T>(IconData icon, String title, List<(T, String)> items, T value, ValueChanged<T> onPick,
            String keyPrefix) =>
        LayoutBuilder(builder: (context, box) {
          final segs = items.fold<double>(6, (a, e) => a + segWidth(e.$2));
          // Поля 16 + 16, значок 24, зазоры 12 и 8.
          final need = 76 + textWidth(title, text, scaler: scaler) + segs;
          if (need <= box.maxWidth) {
            return row(
              icon,
              Text(title, style: text),
              SizedBox(width: segs, child: segmented<T>(items, value, onPick, keyPrefix, full: false)),
            );
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(icon, color: cs.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: text)),
              ]),
              const SizedBox(height: 8),
              segmented<T>(items, value, onPick, keyPrefix, full: true),
            ]),
          );
        });

    final settings = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 12),
      // Название видно всегда: готовое можно переименовать («Дом мамы»).
      TextField(
        key: const ValueKey('point-name'),
        controller: _name,
        maxLength: 30,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: trKey('wp.pointName'),
          counterText: '',
          prefixIcon: Icon(pointGlyph(_icon), color: pointTone(_icon, cs)),
          filled: true,
          fillColor: cs.surfaceContainerHigh,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
        ),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(22)),
        child: Column(children: [
          choiceRow<double>(
            Icons.radar_rounded,
            trKey('wp.zone'),
            [for (final r in kPointRadii) (r, trKey('wp.meters').replaceAll('{n}', '${r.round()}'))],
            _radius,
            (v) => setState(() => _radius = v),
            'point-radius',
          ),
          choiceRow<String>(
            Icons.group_rounded,
            trKey('wp.whose'),
            [
              ('both', trKey('wp.both')),
              (widget.partnerUid, widget.partnerName),
              if (_myUid.isNotEmpty) (_myUid, trKey('wp.me')),
            ],
            _who,
            (v) => setState(() => _who = v),
            'point-who',
          ),
          // Под переключателями — каким придёт пуш, как в макете.
          row(
            Icons.login_rounded,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FitText(trKey('wp.onArrive'), style: text, minScale: .8),
              FitText(_example('arrive'), style: sub, maxLines: 2, minScale: .85),
            ]),
            Switch(key: const ValueKey('point-arrive'), value: _arrive, onChanged: (v) => setState(() => _arrive = v)),
          ),
          row(
            Icons.logout_rounded,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FitText(trKey('wp.onLeave'), style: text, minScale: .8),
              FitText(_example('leave'), style: sub, maxLines: 2, minScale: .85),
            ]),
            Switch(key: const ValueKey('point-leave'), value: _leave, onChanged: (v) => setState(() => _leave = v)),
          ),
        ]),
      ),
    ]);

    // Панель не выше экрана без верхней строки: что не влезло — листается.
    final maxH = math.max(160.0, _size.height - _kb - _saveH - _topH - 96);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: _onFoldDrag,
      onVerticalDragEnd: _onFoldEnd,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxH),
        decoration: BoxDecoration(
          color: cs.surfaceContainer,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Ручка и названия — видны и у свёрнутой панели.
          _Measure(
            onChange: (s) {
              if ((s.height - _peekH).abs() > .5) {
                setState(() => _peekH = s.height + 8);
                WidgetsBinding.instance.addPostFrameCallback((_) => _keepPoint());
              }
            },
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Semantics(
                button: true,
                label: trKey('wp.editPoint'),
                child: GestureDetector(
                  key: const ValueKey('point-panel-handle'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _foldTo(_fold.value < .5),
                  child: SizedBox(
                    height: 26,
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
              presetRow,
            ]),
          ),
          Flexible(child: SingleChildScrollView(child: settings)),
        ]),
      ),
    );
  }
}

/// Сообщает размер ребёнка после раскладки.
class _Measure extends SingleChildRenderObjectWidget {
  const _Measure({required this.onChange, required super.child});
  final ValueChanged<Size> onChange;

  @override
  RenderObject createRenderObject(BuildContext context) => _MeasureBox(onChange);

  @override
  void updateRenderObject(BuildContext context, _MeasureBox renderObject) => renderObject.onChange = onChange;
}

class _MeasureBox extends RenderProxyBox {
  _MeasureBox(this.onChange);
  ValueChanged<Size> onChange;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    final s = size;
    if (s == _last) return;
    _last = s;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChange(s));
  }
}
