import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/xmas_text.dart';
import '../../models/user_data.dart';
import '../../models/xmas_tree.dart';
import '../../models/xmas_tree_geometry.dart';
import '../../services/catalog_service.dart';
import '../../services/locale_service.dart';
import '../../services/offline/media_view_cache.dart';
import '../../services/xmas_tree_service.dart';
import '../../models/custom_theme.dart';
import '../../theme/app_palettes.dart';
import '../../theme/app_theme.dart';
import '../../theme/profile_theme.dart';
import '../../widgets/avatar_widget.dart';
import '../../widgets/common/ambient_clock.dart';
import '../../widgets/xmas/toy_boxes.dart';
import '../../widgets/xmas/toy_sheets.dart';
import '../../debug/perf_ablate.dart';
import '../../widgets/xmas/tree_raster.dart';
import '../../widgets/xmas/tree_draw.dart' show xtEveningToneMatrix;
import '../../widgets/xmas/tree_stage.dart';
import '../../widgets/xmas/tree_sway.dart';
import '../chest_screen.dart';

/// Комната (`xt_room_night`), 1086×1448: рисунок, который владелец прислал
/// 27.11.2026 («вот фон для ёлки наряжать»), ставится как есть, одна на обе
/// темы («всегда уютный тёмный и свет»). Картинка шире экрана телефона, и по
/// бокам её обрезает: середина видимой части — [_roomFocusX], а не центр
/// картинки, иначе за край уходили и огонь камина, и окно. Ёлка встаёт
/// горшком на коврик под этой серединой, снег идёт за стеклом окна слева, у
/// камина справа дышит отсвет. Точки сняты с картинки сеткой.
const double _roomW = 1086, _roomH = 1448;
const double _roomFocusX = 590;
const Offset _rug = Offset(_roomFocusX, 1290);
const Rect _glass = Rect.fromLTRB(0, 270, 278, 915);
const Offset _fire = Offset(950, 955);
const String _roomArt = 'xt_room_night';

/// Комната приглушена (макет: `brightness(.82) saturate(.92)`): главный свет
/// в кадре — ёлка и её гирлянда.
const ColorFilter _roomDim = ColorFilter.matrix(<double>[
  0.7626, 0.0469, 0.0047, 0, 0, //
  0.0139, 0.7988, 0.0047, 0, 0,
  0.0139, 0.0469, 0.7590, 0, 0,
  0, 0, 0, 1, 0,
]);

/// Экран ёлки пары (вариант В макета «Наряжаем ёлку», 26.11.2026): ёлка во
/// весь экран в комнате, снизу плавающая панель. Игрушку берут в листе
/// «Игрушки», она ждёт над панелью: касание по ветке вешает, её же можно
/// перетащить. Повешенную двигают пальцем, утащенная с хвои снимается, долгое
/// нажатие показывает, кто её повесил.
class XmasTreeScreen extends StatefulWidget {
  const XmasTreeScreen({
    super.key,
    required this.theme,
    required this.groupId,
    required this.season,
    required this.partnerName,
    this.userData,
    this.partnerUid = '',
    this.partnerAvatarUrl = '',
  });

  final AppTheme theme;
  final String groupId;
  final int season;
  final String partnerName;
  final UserData? userData;

  /// Партнёр для аватарки в шапке; пусто — кружок с буквой имени.
  final String partnerUid;
  final String partnerAvatarUrl;

  @override
  State<XmasTreeScreen> createState() => _XmasTreeScreenState();
}

class _XmasTreeScreenState extends State<XmasTreeScreen> with TickerProviderStateMixin, AmbientTickerMixin {
  final _stageKey = GlobalKey();

  /// Круг комнаты (снег за окном, отсвет огня) — доля 24-секундного круга.
  /// Идёт от общих часов фоновых анимаций: свой контроллер перерисовывал
  /// весь экран ёлки — комнату, ёлку и игрушки — 120 раз в секунду
  /// (замер 29.11.2026).
  final ValueNotifier<double> _ambient = ValueNotifier(0);

  /// Те же часы в секундах: коробки дышат своими периодами (2,8–3,6 с).
  final ValueNotifier<double> _boxClock = ValueNotifier(0);
  late final AmbientTicker _ambientClock = createAmbientTicker((e) {
    _ambient.value = (e.inMicroseconds % 24000000) / 24000000;
    _boxClock.value = e.inMicroseconds / 1e6;
  });

  /// Коробка, у которой поднята крышка: её лист открыт или открывается.
  String? _openBox;

  String? _pick;
  XtGhost? _ghost;
  String? _dragId;
  Offset _dragOffset = Offset.zero;
  String? _toast;
  Timer? _toastTimer;
  Set<String> _known = {};

  XmasTreeService get _svc => XmasTreeService.instance;
  String get _me => widget.userData?.uid ?? _svc.myUid;
  String get _lang => LocaleService.instance.language.code;
  String _name(String toy) => CatalogService.instance.xmasToy(toy)?.name(_lang) ?? toy;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ambientClock.stop();
    } else {
      _ambientClock.start();
    }
  }

  @override
  void initState() {
    super.initState();
    _svc.addListener(_onState);
    unawaited(CatalogService.instance.ensureXmasArt());
    unawaited(_svc.bind(widget.groupId, widget.season, _me).then((_) {
      _known = {for (final t in _svc.state?.toys ?? const <TreeToy>[]) t.id};
      _svc.markSeen();
    }));
  }

  @override
  void dispose() {
    _svc.removeListener(_onState);
    _svc.markSeen();
    _ambientClock.dispose();
    _ambient.dispose();
    _boxClock.dispose();
    _toastTimer?.cancel();
    super.dispose();
  }

  /// Партнёр повесил игрушку — короткая строка сверху.
  void _onState() {
    final toys = _svc.state?.toys ?? const <TreeToy>[];
    final now = {for (final t in toys) t.id};
    if (_known.isNotEmpty) {
      for (final t in toys) {
        if (!_known.contains(t.id) && t.author != _me && !t.id.startsWith('tmp')) {
          _say(xt('xt.partnerHung', {'name': widget.partnerName, 'toy': _name(t.toy)}));
        }
      }
    }
    _known = now;
    if (mounted) setState(() {});
  }

  void _say(String text) {
    _toastTimer?.cancel();
    setState(() => _toast = text);
    _toastTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  bool get _archived => xtActiveSeason(xtNow()) != widget.season;

  // ── касания по ёлке ──

  XtFrame? get _frame {
    final box = _stageKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null ? null : XtFrame(box.size.width);
  }

  /// Поворот ёлки в последнем кадре: палец касается качающейся ёлки.
  double _yaw = kXtYaw;

  /// Точка касания → место на ёлке в обычном повороте (так хранятся игрушки).
  Offset _still(Offset u) => xtUnsway(_svc.state?.tree.kind ?? 'fir', u.dx, u.dy, _yaw);

  Offset? _unitsFromGlobal(Offset global) {
    final box = _stageKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return null;
    return _still(XtFrame(box.size.width).toUnits(box.globalToLocal(global)));
  }

  /// Можно ли повесить игрушку с подвесом в [u]: на хвое и не за коробкой.
  /// За коробкой её не взять — нажатие достаётся коробке (01.12.2026).
  /// Середина игрушки размера [size] висит на 7·size ниже подвеса.
  bool _canHang(Offset u, [double size = 1]) =>
      xtCanHang(_svc.state?.tree.kind ?? 'fir', u.dx, u.dy) && !xtUnderBox(u + Offset(0, 7 * size));

  Future<void> _hangAt(String toy, Offset u) async {
    if (!_canHang(u)) {
      _say(xt('xt.notHere'));
      return;
    }
    HapticFeedback.selectionClick();
    final err = await _svc.hang(toy, (u.dx * 10).round() / 10, (u.dy * 10).round() / 10);
    if (!mounted) return;
    if (err == 'full') _say(xt('xt.full'));
    if (err == 'offline') _say(xt('xt.failed'));
    if (err == 'not_owned') unawaited(_svc.refresh());
    if ((_svc.freeToys[toy] ?? 0) <= 0 && _pick == toy) setState(() => _pick = null);
  }

  void _onTap(TapUpDetails d) {
    final f = _frame, s = _svc.state;
    if (f == null || s == null) return;
    final u = f.toUnits(d.localPosition);
    if (_pick != null) {
      unawaited(_hangAt(_pick!, _still(u - const Offset(0, 5))));
    } else if (xtToyAt(s.tree.kind, s.toys, u, yaw: _yaw) == null) {
      _say(xt('xt.pickFirst'));
    }
  }

  Future<void> _onLongPress(LongPressStartDetails d) async {
    final f = _frame, s = _svc.state;
    if (f == null || s == null) return;
    final t = xtToyAt(s.tree.kind, s.toys, f.toUnits(d.localPosition), yaw: _yaw);
    if (t == null) return;
    HapticFeedback.mediumImpact();
    final who = t.author == _me ? (widget.userData?.displayName ?? '') : widget.partnerName;
    // размер до правки: отказ сервера возвращает игрушку к нему
    var saved = t.size;
    final off = await showToyInfo(
      context,
      toy: t,
      who: who,
      onSize: (v) => _svc.previewSize(t.id, v),
      onSizeEnd: (v) async {
        if (await _svc.resize(t.id, v, from: saved)) {
          saved = xtToySizeStep(v);
        } else if (mounted) {
          _say(xt('xt.failed'));
        }
      },
    );
    if (off == true) _takeOff(t);
  }

  void _takeOff(TreeToy t) {
    unawaited(_svc.remove(t.id));
    _say(t.author == _me ? xt('xt.backToBox', {'toy': _name(t.toy)}) : xt('xt.backToPartner', {'toy': _name(t.toy), 'name': widget.partnerName}));
  }

  // ── одним пальцем игрушку тащат, двумя меняют ей размер ──
  // Жест масштаба покрывает и перетаскивание: у одного распознавателя не
  // бывает отдельных «тащить» и «растянуть». Когда палец добавился или
  // убрался, распознаватель заканчивает жест (`pointerCount` > 0 — ещё есть
  // пальцы) и начинает новый с другим числом пальцев.

  /// Игрушка, которую растягивают двумя пальцами, и её размер до начала.
  String? _pinchId;
  double _pinchFrom = 1;

  /// Игрушка, которую тащили, когда лёг второй палец: растягивается она.
  String? _handoffId;

  /// После двух пальцев один оставшийся ничего не тащит, пока не подняты все:
  /// иначе, убирая пальцы, человек уносил бы игрушку с ветки.
  bool _pinchLock = false;

  /// Пальцы на ёлке и куда лёг первый: двумя пальцами растягивается игрушка
  /// под первым (человек касается игрушки, потом добавляет второй палец), а
  /// не под серединой между пальцами — та уходит с игрушки вбок.
  int _fingers = 0;
  Offset? _firstDown;

  void _onScaleStart(ScaleStartDetails d) {
    final f = _frame, s = _svc.state;
    if (f == null || s == null) return;
    final u = f.toUnits(d.localFocalPoint);
    if (d.pointerCount >= 2) {
      final id = _handoffId, first = _firstDown;
      _handoffId = null;
      final t = (id == null ? null : s.toys.where((o) => o.id == id).firstOrNull) ??
          (first == null ? null : xtToyAt(s.tree.kind, s.toys, f.toUnits(first), yaw: _yaw)) ??
          xtToyAt(s.tree.kind, s.toys, u, yaw: _yaw);
      if (t == null) return;
      HapticFeedback.selectionClick();
      setState(() {
        _pinchId = t.id;
        _pinchFrom = t.size;
      });
      return;
    }
    if (_pinchLock) return;
    final t = xtToyAt(s.tree.kind, s.toys, u, yaw: _yaw);
    if (t == null) return;
    setState(() {
      _dragId = t.id;
      _dragOffset = Offset(t.x, t.y) - _still(u);
      _ghost = XtGhost(t.toy, Offset(t.x, t.y), size: t.size);
    });
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    final pinch = _pinchId;
    if (pinch != null) {
      if (d.pointerCount >= 2) _svc.previewSize(pinch, _pinchFrom * d.scale);
      return;
    }
    final f = _frame;
    if (_dragId == null || f == null || _ghost == null) return;
    setState(() => _ghost = XtGhost(_ghost!.toy, _still(f.toUnits(d.localFocalPoint)) + _dragOffset, size: _ghost!.size));
  }

  void _onScaleEnd(ScaleEndDetails d) {
    final more = d.pointerCount > 0;
    final pinch = _pinchId;
    if (pinch != null) {
      final from = _pinchFrom;
      setState(() {
        _pinchId = null;
        _pinchLock = more;
      });
      final now = _svc.state?.toys.where((o) => o.id == pinch).firstOrNull?.size ?? from;
      if ((now - from).abs() > 0.001) unawaited(_resize(pinch, now, from));
      return;
    }
    if (!more) _pinchLock = false;
    final id = _dragId, g = _ghost, s = _svc.state;
    setState(() {
      _dragId = null;
      _ghost = null;
    });
    if (id == null || g == null || s == null) return;
    final t = s.toys.where((o) => o.id == id).firstOrNull;
    if (t == null) return;
    // лёг второй палец: игрушка остаётся на ветке и дальше растягивается
    if (more) _handoffId = id;
    if (_canHang(g.at, t.size)) {
      unawaited(_svc.move(id, (g.at.dx * 10).round() / 10, (g.at.dy * 10).round() / 10));
    } else if (!more) {
      _takeOff(t);
    }
  }

  Future<void> _resize(String id, double size, double from) async {
    if (!await _svc.resize(id, size, from: from) && mounted) _say(xt('xt.failed'));
  }

  // ── игрушка «в руке» тащится с плашки ──

  void _handDrag(Offset global) {
    final u = _unitsFromGlobal(global);
    if (u == null || _pick == null) return;
    setState(() => _ghost = XtGhost(_pick!, u - const Offset(0, 6)));
  }

  void _handDrop() {
    final g = _ghost, p = _pick;
    setState(() => _ghost = null);
    if (g == null || p == null) return;
    unawaited(_hangAt(p, g.at));
  }

  /// Нажатие на коробку (макет, вариант «Коробка приседает»): коробка
  /// приседает, через 150 мс поднимается крышка, через 520 мс — лист на её
  /// разделе. В коробке пусто (всё на ёлке) — лист сразу на «Ещё»: игрушки
  /// за монеты и из сундука.
  Future<void> _onBox(String cat) async {
    if (_openBox != null) return;
    HapticFeedback.selectionClick();
    _openBox = cat;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;
    setState(() {});
    await Future<void>.delayed(const Duration(milliseconds: 370));
    if (!mounted) return;
    await _openPicker(cat, xtBoxFree(cat, _svc.freeToys).isEmpty);
  }

  Future<void> _openPicker([String cat = 'all', bool more = false]) async {
    final r = await showToyPicker(context, cat: cat, more: more, onCoins: widget.userData?.applyServerCoins);
    // лист закрылся — крышка коробки вернулась на место
    if (mounted && _openBox != null) setState(() => _openBox = null);
    if (!mounted || r == null) return;
    switch (r) {
      case ToyPickHang(:final toy):
        setState(() => _pick = toy);
      case ToyPickChest():
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ChestScreen(
            theme: widget.theme,
            groupId: widget.groupId,
            partnerName: widget.partnerName,
            onCoins: widget.userData?.applyServerCoins,
            userData: widget.userData,
          ),
          settings: const RouteSettings(name: '/chest'),
        ));
        unawaited(_svc.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    // Комната всегда ночная, поэтому и всё поверх неё — в тёмной версии темы
    // человека, какой бы режим ни стоял в приложении.
    // Без данных человека (превью, тесты) — тёмная версия той же палитры.
    final night = widget.theme.isDark
        ? widget.theme
        : (widget.userData?.themeIn(Brightness.dark) ?? buildAppTheme(paletteFor(widget.theme.index, const []), Brightness.dark));
    final theme = ProfileTheme.themeFor(night);
    final cs = theme.colorScheme;
    final s = _svc.state;
    final tree = s?.tree ?? const PairTree();
    final toys = s?.toys ?? const <TreeToy>[];
    final mine = toys.where((t) => t.author == _me).length;
    return Theme(
      data: theme,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth, h = c.maxHeight;
          final k = math.max(w / _roomW, h / _roomH);
          // середина экрана — на [_roomFocusX], но картинка не отходит от краёв
          final ox = (w / 2 - _roomFocusX * k).clamp(w - _roomW * k, 0.0).toDouble(), oy = h - _roomH * k;
          Offset room(Offset p) => Offset(ox + p.dx * k, oy + p.dy * k);
          final rug = room(_rug);
          // Ёлка от ковра до полки с домиком (макет «Коробки под ёлкой»,
          // 29.11.2026; было min(w·1,13, h·0,58)). Низ горшка — на ковре.
          final side = math.min(w * 1.56, h * 0.72);
          final stageTop = rug.dy - (101.5 + 8) / kXtSpan * side;
          final glass = Rect.fromPoints(room(_glass.topLeft), room(_glass.bottomRight));
          final fire = room(_fire);
          final pad = MediaQuery.paddingOf(context);
          // коробки и тень — в точках макета, растут вместе с ёлкой
          final kb = side / kXtBoxesTreeSide;
          final free = _svc.freeToys;
          return Stack(
            children: [
              // Неподвижный задник одной картинкой: комната (притушена — главный
              // свет в кадре ёлка), тень ёлки на ковре и виньетка. Видеочип
              // заливает экран им один раз за кадр, а не трижды: кадр экрана
              // ёлки занимал 23 мс при 8,3 мс на обновление 120 Гц, и
              // открытие дёргалось (29.11.2026). Виньетка лежит под ёлкой, а
              // не над ней — разница только у самых краёв кадра.
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: Stack(
                      children: [
                        Positioned(
                          left: ox,
                          top: oy,
                          width: _roomW * k,
                          height: _roomH * k,
                          child: PerfAblate.off('room')
                              ? const ColoredBox(color: Color(0xFF3A2A22))
                              : PerfAblate.off('dim')
                                  ? const _Room()
                                  : const ColorFiltered(colorFilter: _roomDim, child: _Room()),
                        ),
                        Positioned(
                          left: rug.dx - 155 * kb,
                          top: rug.dy - 1.9 * kb - 28 * kb,
                          width: 310 * kb,
                          height: 56 * kb,
                          child: const _TreeShadow(),
                        ),
                        if (!PerfAblate.off('dim')) const Positioned.fill(child: _Vignette()),
                      ],
                    ),
                  ),
                ),
              ),
              if (!PerfAblate.off('snow')) Positioned.fromRect(rect: glass, child: _WindowSnow(anim: _ambient)),
              // отсвет шириной в 600 точек комнаты: камин и пол перед ним
              if (!PerfAblate.off('fire'))
                Positioned(left: fire.dx - 300 * k, top: fire.dy - 300 * k, width: 600 * k, height: 600 * k, child: _FireGlow(anim: _ambient)),
              Positioned(
                left: rug.dx - side / 2,
                top: stageTop,
                width: side,
                height: side,
                child: Listener(
                  // как у детектора ниже: он «прозрачный» и попаданием себя не
                  // считает, а Listener по умолчанию верит ребёнку и пальцев не видел бы
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (e) {
                    if (_fingers++ == 0) _firstDown = e.localPosition;
                  },
                  onPointerUp: (_) => _fingers = math.max(0, _fingers - 1),
                  onPointerCancel: (_) => _fingers = math.max(0, _fingers - 1),
                  child: GestureDetector(
                  key: _stageKey,
                  behavior: HitTestBehavior.translucent,
                  onTapUp: _onTap,
                  onLongPressStart: _onLongPress,
                  onScaleStart: _onScaleStart,
                  onScaleUpdate: _onScaleUpdate,
                  onScaleEnd: _onScaleEnd,
                  // Игрушка в руке — ёлка перестаёт качаться, чтобы вешать было
                  // точно. И пока не готовы все позы качания, ёлка стоит на
                  // средней: качаясь, она заказывала бы позы, которых ещё нет.
                  child: ValueListenableBuilder<int>(
                    valueListenable: XtTreeRaster.ready,
                    builder: (context, _, _) => XtSway(
                    calm: _pick != null ||
                        _ghost != null ||
                        _pinchId != null ||
                        !XtTreeRaster.allReady(tree.kind,
                            garland: tree.garland, side: side, dpr: MediaQuery.devicePixelRatioOf(context), lit: !PerfAblate.off('lit')),
                    builder: (context, yaw) {
                      _yaw = yaw;
                      return TreeStage(
                        side: side,
                        tree: tree,
                        toys: toys,
                        ghost: _ghost,
                        hidden: _dragId,
                        yaw: yaw,
                        lit: !PerfAblate.off('lit'),
                        sways: true,
                      );
                    },
                  ),
                  ),
                  ),
                ),
              ),
              // коробки с игрушками под нижними ветками: нажатие — лист на их разделе
              for (var i = 0; i < (PerfAblate.off('boxes') ? 0 : kXtToyBoxes.length); i++)
                Builder(builder: (context) {
                  final b = kXtToyBoxes[i];
                  final f = XtToyBox.frame(b, i, kb);
                  return Positioned(
                    left: rug.dx + b.x * kb - f.corner.dx,
                    top: rug.dy + b.y * kb - f.corner.dy,
                    width: f.size.width,
                    height: f.size.height,
                    child: XtToyBox(
                      spec: b,
                      index: i,
                      k: kb,
                      free: xtBoxFree(b.cat, free),
                      open: _openBox == b.cat,
                      clock: MediaQuery.disableAnimationsOf(context) ? null : _boxClock,
                      // вечерний свет ёлки в середине коробки: слева синяя
                      // тень, справа отсвет камина (30.11.2026, владелец:
                      // «коробки без освещения и не вписываются в сцену»)
                      tone: PerfAblate.off('lit')
                          ? null
                          : xtEveningToneMatrix(
                              (rug.dx + b.x * kb - f.corner.dx + f.size.width / 2 - (rug.dx - side / 2)) / side * kXtSpan - 8,
                              (rug.dy + b.y * kb - f.corner.dy + f.size.height / 2 - stageTop) / side * kXtSpan - 8,
                            ),
                      onTap: () => _onBox(b.cat),
                      // игрушку, уже висящую за коробкой, берут пальцем
                      yields: (u) => s == null ? false : xtToyAt(tree.kind, toys, u, yaw: _yaw) != null,
                    ),
                  );
                }),
              // виньетка: панели не лежат на пёстром рисунке, взгляд идёт к ёлке
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _TopBar(
                        title: xt('xt.title', {'s': xtSeasonLabel(widget.season)}),
                        subtitle: xt('xt.split', {'me': mine, 'name': widget.partnerName, 'him': toys.length - mine}),
                        me: widget.userData?.displayName ?? '',
                        partner: widget.partnerName,
                        meUid: _me,
                        meAvatar: widget.userData?.avatarUrl ?? '',
                        partnerUid: widget.partnerUid,
                        partnerAvatar: widget.partnerAvatarUrl,
                      ),
                      if (_archived)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                          child: _Banner(text: xt('xt.archived')),
                        ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                top: pad.top + (_archived ? 132 : 70),
                child: _Toast(text: _toast),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: pad.bottom + 92,
                child: _HandChip(
                  toy: _pick,
                  label: _pick == null ? '' : xt('xt.hand', {'toy': _name(_pick!)}),
                  onClose: () => setState(() => _pick = null),
                  onDrag: _handDrag,
                  onDrop: _handDrop,
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: pad.bottom + 18,
                child: Center(
                  child: _Toolbar(
                    tree: tree,
                    onStar: () => _svc.setTree(star: !tree.star),
                    onGarland: () => _svc.setTree(garland: !tree.garland),
                    onStyle: () => _openPicker('tree'),
                    onToys: () => _openPicker(),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

class _Room extends StatelessWidget {
  const _Room();

  @override
  Widget build(BuildContext context) {
    final debug = xtDebugArt;
    if (debug != null) {
      return Image(image: debug(_roomArt), fit: BoxFit.cover, alignment: Alignment.bottomCenter);
    }
    return ListenableBuilder(
      listenable: CatalogService.instance,
      builder: (context, _) {
        final art = CatalogService.instance.giftArt(_roomArt);
        final url = art?.lgUrl ?? art?.smUrl;
        final cs = Theme.of(context).colorScheme;
        if (url == null) return ColoredBox(color: cs.surfaceContainer);
        return Image(
          image: CachedNetworkImageProvider(url, cacheManager: OfflineImageCacheManager.instance),
          fit: BoxFit.cover,
          alignment: Alignment.bottomCenter,
          gaplessPlayback: true,
          frameBuilder: (_, child, frame, sync) => AnimatedOpacity(
            opacity: frame == null && !sync ? 0 : 1,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            child: child,
          ),
          errorBuilder: (_, _, _) => ColoredBox(color: cs.surfaceContainer),
        );
      },
    );
  }
}

/// Снег за стеклом окна: несколько хлопьев медленно падают и покачиваются.
class _WindowSnow extends StatelessWidget {
  const _WindowSnow({required this.anim});
  final ValueListenable<double> anim;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(builder: (context, c) {
        final r = c.maxWidth / 2;
        return ClipRRect(
          borderRadius: BorderRadius.vertical(top: Radius.circular(r)),
          child: CustomPaint(painter: _SnowPainter(anim), size: Size(c.maxWidth, c.maxHeight)),
        );
      }),
    );
  }
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.anim) : super(repaint: anim);
  final ValueListenable<double> anim;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.white.withValues(alpha: 0.9);
    final t = anim.value * 24;
    for (var i = 0; i < 18; i++) {
      final speed = 1 / (6 + (i % 5) * 1.4);
      final y = ((t * speed + i * 0.137) % 1.0) * (size.height + 8) - 4;
      final x = ((i * 37) % 100) / 100 * size.width + math.sin(t * 0.8 + i) * 4;
      canvas.drawCircle(Offset(x, y), i % 3 == 0 ? 1.2 : 1.7, p);
    }
  }

  @override
  bool shouldRepaint(_SnowPainter old) => false;
}

/// Отсвет огня: тёплое пятно у камина мягко дышит.
class _FireGlow extends StatelessWidget {
  const _FireGlow({required this.anim});
  final ValueListenable<double> anim;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: anim,
        builder: (context, _) {
          final t = anim.value * 24;
          final o = (still ? 0.55 : 0.5 + 0.18 * math.sin(t * 2.4) + 0.08 * math.sin(t * 5.3)).clamp(0.0, 1.0);
          // Прозрачность — в самих цветах градиента, а не слоем Opacity:
          // тот вёл кадр через отдельный буфер на 600 точек комнаты.
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [const Color(0xFFFFBE5A).withValues(alpha: 0.4 * o), const Color(0x00FF963C)],
                stops: const [0, 1],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Затемнение сцены под заголовком и панелью и по углам, как в макете:
/// сверху 150 точек, снизу 120, по краям овал CSS `radial-gradient(120% 90%
/// at 50% 58%, transparent 58%, rgba(8,6,12,.55))` — полуоси 1,2 ширины и
/// 0,9 высоты экрана, а не круг: круг затемнял бы коробки и верх втрое.
class _Vignette extends StatelessWidget {
  const _Vignette();

  @override
  Widget build(BuildContext context) => const CustomPaint(painter: _VignettePainter(), size: Size.infinite);
}

class _VignettePainter extends CustomPainter {
  const _VignettePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = xtEllipseGradient(
          Offset(w / 2, h * 0.58),
          1.2 * w,
          0.9 * h,
          const [Color(0x0008060C), Color(0x0008060C), Color(0x8C08060C)],
          const [0, 0.58, 1],
        ),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, 150),
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB80A0A16), Color(0x000A0A16)]).createShader(Rect.fromLTWH(0, 0, w, 150)),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h - 120, w, 120),
      Paint()..shader = const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0x9E0C080A), Color(0x000C080A)]).createShader(Rect.fromLTWH(0, h - 120, w, 120)),
    );
  }

  @override
  bool shouldRepaint(_VignettePainter old) => false;
}

/// Тень ёлки на ковре: овал CSS `radial-gradient(closest-side, …)` в поле
/// 310×56 макета — полуоси во всё поле, а не круг по короткой стороне.
class _TreeShadow extends StatelessWidget {
  const _TreeShadow();

  @override
  Widget build(BuildContext context) => const CustomPaint(painter: _TreeShadowPainter(), size: Size.infinite);
}

class _TreeShadowPainter extends CustomPainter {
  const _TreeShadowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawOval(
      r,
      Paint()
        ..shader = xtEllipseGradient(
          r.center,
          size.width / 2,
          size.height / 2,
          const [Color(0x9E0C0604), Color(0x470C0604), Color(0x000C0604)],
          const [0, 0.6, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_TreeShadowPainter old) => false;
}

/// Радиальный градиент овалом: полуоси [rx] по горизонтали и [ry] по вертикали.
@visibleForTesting
Shader xtEllipseGradient(Offset c, double rx, double ry, List<Color> colors, List<double> stops) {
  final k = ry / rx;
  return ui.Gradient.radial(
    c,
    rx,
    colors,
    stops,
    TileMode.clamp,
    Float64List.fromList([1, 0, 0, 0, 0, k, 0, 0, 0, 0, 1, 0, 0, c.dy * (1 - k), 0, 1]),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.subtitle,
    required this.me,
    required this.partner,
    required this.meUid,
    required this.meAvatar,
    required this.partnerUid,
    required this.partnerAvatar,
  });
  final String title, subtitle, me, partner, meUid, meAvatar, partnerUid, partnerAvatar;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Фото профиля, без фото — буква имени (01.12.2026: в шапке стояли
    // одни буквы, «почему справа нет аватарок»). Рамки не надеваем: кружок
    // мелкий, рамка вылезла бы на подпись.
    Widget ava(String uid, String url, String name, Color tint) => Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: cs.surface, width: 2)),
          child: AvatarWidget(uid: uid, liveUrl: url, name: name, size: 28, primary: tint, showFrame: false),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
      child: Row(
        children: [
          IconButton.filledTonal(
            tooltip: xt('xt.back'),
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: ProfileTheme.displayFont, fontSize: 18, fontWeight: FontWeight.w700, color: cs.onSurface)),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          SizedBox(
            width: 56,
            height: 32,
            child: Stack(
              children: [
                Positioned(left: 0, child: ava(meUid, meAvatar, me, cs.primary)),
                Positioned(left: 22, child: ava(partnerUid, partnerAvatar, partner, cs.tertiary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          Icon(Icons.history_rounded, color: cs.onTertiaryContainer),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.35, color: cs.onTertiaryContainer))),
        ],
      ),
    );
  }
}

class _Toast extends StatelessWidget {
  const _Toast({required this.text});
  final String? text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: AnimatedSlide(
        offset: text == null ? const Offset(0, -0.3) : Offset.zero,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: text == null ? 0 : 1,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(color: cs.inverseSurface, borderRadius: BorderRadius.circular(18)),
            child: Text(text ?? '', style: TextStyle(fontSize: 13, height: 1.35, color: cs.onInverseSurface)),
          ),
        ),
      ),
    );
  }
}

class _HandChip extends StatelessWidget {
  const _HandChip({required this.toy, required this.label, required this.onClose, required this.onDrag, required this.onDrop});
  final String? toy;
  final String label;
  final VoidCallback onClose;
  final ValueChanged<Offset> onDrag;
  final VoidCallback onDrop;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = toy == null ? null : CatalogService.instance.xmasToy(toy!);
    return AnimatedSlide(
      offset: toy == null ? const Offset(0, 0.4) : Offset.zero,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: toy == null ? 0 : 1,
        duration: const Duration(milliseconds: 320),
        child: IgnorePointer(
          ignoring: toy == null,
          child: GestureDetector(
            onPanUpdate: (d) => onDrag(d.globalPosition),
            onPanEnd: (_) => onDrop(),
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
              decoration: BoxDecoration(color: cs.inverseSurface, borderRadius: BorderRadius.circular(99)),
              child: Row(
                children: [
                  SizedBox.square(dimension: 36, child: t == null ? null : XtArt(t.pickArt, side: 36)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cs.onInverseSurface))),
                  IconButton(
                    tooltip: xt('xt.putBack'),
                    onPressed: onClose,
                    icon: Icon(Icons.close_rounded, color: cs.onInverseSurface),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.tree, required this.onStar, required this.onGarland, required this.onStyle, required this.onToys});
  final PairTree tree;
  final VoidCallback onStar, onGarland, onStyle, onToys;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget tog(IconData icon, String tip, bool on, VoidCallback tap) => IconButton(
          tooltip: tip,
          isSelected: on,
          onPressed: tap,
          style: IconButton.styleFrom(
            fixedSize: const Size(48, 48),
            backgroundColor: on ? cs.secondaryContainer : Colors.transparent,
            foregroundColor: on ? cs.onSecondaryContainer : cs.onSurfaceVariant,
          ),
          icon: Icon(icon),
        );
    // На 320 точках со шрифтом 130% панель с «+» шире экрана (найдено
    // 01.12.2026): там кнопка без значка, а надпись ужимается, но не режется.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LayoutBuilder(builder: (context, c) {
        final roomy = c.maxWidth >= 340;
        final label = FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(xt('xt.toys'), maxLines: 1, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        );
        final style = FilledButton.styleFrom(
          padding: EdgeInsets.symmetric(horizontal: roomy ? 20 : 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        );
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(color: cs.surfaceContainerLowest, borderRadius: BorderRadius.circular(99)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  tog(Icons.star_rounded, xt('xt.star'), tree.star, onStar),
                  tog(Icons.lightbulb_rounded, xt('xt.garland'), tree.garland, onGarland),
                  tog(Icons.park_rounded, xt('xt.style'), false, onStyle),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: SizedBox(
                height: 58,
                child: roomy
                    ? FilledButton.icon(onPressed: onToys, style: style, icon: const Icon(Icons.add_rounded), label: label)
                    : FilledButton(onPressed: onToys, style: style, child: label),
              ),
            ),
          ],
        );
      }),
    );
  }
}
