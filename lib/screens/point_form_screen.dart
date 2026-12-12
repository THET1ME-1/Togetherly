import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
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
/// https://claude.ai/artifact/AqjFKkUzQ6g6PbSy9h5tg5): отдельный экран, не
/// лист. Карта двигается — точка в центре, круг показывает зону. Всё выбирает
/// человек сам: название, зону, чей приход, сообщать ли о приходе и уходе.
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

class _PointFormScreenState extends State<PointFormScreen> {
  static const _fallback = LatLng(47.0105, 28.8638);

  final _map = MapController();
  final _search = TextEditingController();
  final _name = TextEditingController();
  late LatLng _center = widget.edit?.at ?? widget.start ?? _fallback;
  late String _icon = widget.edit?.icon ?? kPointPresets.first.icon;
  late bool _custom = widget.edit != null && !kPointPresets.any((p) => trKey(p.key) == widget.edit!.name);
  late double _radius = widget.edit?.radius ?? 200;
  late String _who = widget.edit?.who ?? 'both';
  late bool _arrive = widget.edit?.arrive ?? true;
  late bool _leave = widget.edit?.leave ?? false;
  List<({LatLng at, String title})> _found = const [];
  Timer? _searchDebounce;
  bool _saving = false;

  String get _myUid => PocketBaseService().userId ?? '';

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    _name.text = e?.name ?? trKey(kPointPresets.first.key);
    if (e == null && widget.start == null) _locate();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    _name.dispose();
    super.dispose();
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
    if (!PointFormScreen.debugNoTiles) {
      try {
        _map.move(p, 16);
      } catch (_) {}
    }
    setState(() => _center = p);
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

  void _pickPreset(PointPreset p) {
    HapticFeedback.selectionClick();
    setState(() {
      _custom = false;
      _icon = p.icon;
      _name.text = trKey(p.key);
    });
  }

  void _pickCustom() {
    HapticFeedback.selectionClick();
    setState(() {
      _custom = true;
      _icon = 'location_on';
      _name.clear();
    });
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

  @override
  Widget build(BuildContext context) {
    final cs = ProfileTheme.schemeFor(widget.theme);
    final media = MediaQuery.of(context);
    final text = AppFonts.onest(size: 15, weight: 600, color: cs.onSurface);
    final sub = AppFonts.onest(size: 13, weight: 500, color: cs.onSurfaceVariant);

    final scaler = MediaQuery.textScalerOf(context);

    // Готовые названия и «Своё» — по правилу Kadr ([BalancedChips]): строки
    // во всю ширину, кнопки по длине подписей, узко — строки поровну.
    final presets = [
      for (final p in kPointPresets) (key: 'point-preset-${p.icon}', label: trKey(p.key), glyph: p.glyph,
          on: !_custom && _icon == p.icon, tap: () => _pickPreset(p)),
      (key: 'point-custom', label: trKey('wp.ptCustom'), glyph: Icons.edit_rounded, on: _custom, tap: _pickCustom),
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
    // Обычная ширина сегмента: подпись и поля по 10.
    double segWidth(String label) => textWidth(label, segStyle, scaler: scaler) + 20;

    // Переключатель: рядом с подписью — своей ширины; под подписью — во всю
    // ширину, сегменты по длине подписей (как «Все / Фильмы / Сериалы» в Kadr).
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

    // Строка с выбором. Подпись и переключатель меряются шрифтом телефона:
    // влезают рядом — рядом, как в макете; нет — переключатель под подписью
    // во всю ширину, а не с обрезанными подписями.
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

    final partner = widget.partnerName;
    return Theme(
      data: ProfileTheme.data(cs),
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(children: [
                Material(
                  color: cs.surfaceContainerHigh,
                  shape: const CircleBorder(),
                  child: IconButton(
                    key: const ValueKey('point-close'),
                    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(trKey(widget.edit == null ? 'wp.newPoint' : 'wp.editPoint'),
                      style: AppFonts.unbounded(size: 20, weight: 700, color: cs.onSurface)),
                ),
              ]),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // Карта: точка в центре, круг — зона.
                  ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: SizedBox(
                      // 240, а не 200 из макета: при 200 капля остриём в
                      // центре уходила верхом под поле поиска (замер
                      // 12.12.2026: верх капли 57, низ поля 56 + тень).
                      height: 240,
                      child: Stack(children: [
                        Positioned.fill(
                          child: FlutterMap(
                            mapController: _map,
                            options: MapOptions(
                              initialCenter: _center,
                              initialZoom: 16,
                              backgroundColor: MapTiles.paletteOf(widget.theme).land,
                              interactionOptions: const InteractionOptions(
                                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                              ),
                              onPositionChanged: (cam, _) => setState(() => _center = cam.center),
                            ),
                            children: [
                              if (!PointFormScreen.debugNoTiles) ThemedMapLayer(theme: widget.theme),
                              PointZoneLayer(
                                zones: [PointZone(_center, _radius, pointTone(_icon, cs))],
                                fill: .12,
                                stroke: .6,
                              ),
                            ],
                          ),
                        ),
                        // Булавка остриём в центре карты — там и встанет точка.
                        IgnorePointer(
                          child: Center(
                            child: Transform.translate(
                              offset: Offset(0, -PointPin.heightFor(48) / 2),
                              child: PointPin(
                                icon: pointGlyph(_icon),
                                color: pointTone(_icon, cs),
                                ring: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 12,
                          right: 12,
                          top: 12,
                          child: Material(
                            color: cs.surface,
                            borderRadius: BorderRadius.circular(22),
                            child: TextField(
                              key: const ValueKey('point-search'),
                              controller: _search,
                              onChanged: _onSearch,
                              style: AppFonts.onest(size: 15, color: cs.onSurface),
                              decoration: InputDecoration(
                                hintText: trKey('wp.searchAddr'),
                                prefixIcon: const Icon(Icons.search_rounded),
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                            ),
                          ),
                        ),
                        if (_found.isNotEmpty)
                          Positioned(
                            left: 12,
                            right: 12,
                            top: 62,
                            child: Material(
                              color: cs.surface,
                              borderRadius: BorderRadius.circular(18),
                              clipBehavior: Clip.antiAlias,
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                for (final f in _found.take(4))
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
                            ),
                          ),
                        Positioned(
                          right: 12,
                          bottom: 12,
                          child: Material(
                            color: cs.surface,
                            shape: const StadiumBorder(),
                            child: InkWell(
                              key: const ValueKey('point-here'),
                              customBorder: const StadiumBorder(),
                              onTap: () => _locate(tapped: true),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  const Icon(Icons.my_location_rounded, size: 19),
                                  const SizedBox(width: 6),
                                  Text(trKey('wp.iAmHere'), style: AppFonts.onest(size: 13.5, weight: 600)),
                                ]),
                              ),
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 14),
                    child: Text(trKey('wp.moveMap'), textAlign: TextAlign.center, style: sub),
                  ),
                  presetRow,
                  if (_custom) ...[
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('point-name'),
                      controller: _name,
                      autofocus: true,
                      maxLength: 30,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: trKey('wp.pointName'),
                        filled: true,
                        fillColor: cs.surfaceContainerHigh,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(22)),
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
                          (widget.partnerUid, partner),
                          if (_myUid.isNotEmpty) (_myUid, trKey('wp.me')),
                        ],
                        _who,
                        (v) => setState(() => _who = v),
                        'point-who',
                      ),
                      // Под переключателями — каким придёт пуш, как в макете
                      // («Аня пришла домой»).
                      row(
                        Icons.login_rounded,
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          FitText(trKey('wp.onArrive'), style: text, minScale: .8),
                          FitText(_example('arrive'), style: sub, maxLines: 2, minScale: .85),
                        ]),
                        Switch(
                          key: const ValueKey('point-arrive'),
                          value: _arrive,
                          onChanged: (v) => setState(() => _arrive = v),
                        ),
                      ),
                      row(
                        Icons.logout_rounded,
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          FitText(trKey('wp.onLeave'), style: text, minScale: .8),
                          FitText(_example('leave'), style: sub, maxLines: 2, minScale: .85),
                        ]),
                        Switch(
                          key: const ValueKey('point-leave'),
                          value: _leave,
                          onChanged: (v) => setState(() => _leave = v),
                        ),
                      ),
                    ]),
                  ),
                  if (widget.edit != null) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      key: const ValueKey('point-delete'),
                      onPressed: _delete,
                      icon: Icon(Icons.delete_outline_rounded, color: cs.error),
                      label: Text(trKey('wp.deletePoint'), style: AppFonts.onest(size: 15, weight: 600, color: cs.error)),
                    ),
                  ],
                ]),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + media.padding.bottom),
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
          ]),
        ),
      ),
    );
  }
}
