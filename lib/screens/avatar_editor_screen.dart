import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../dict_strings.dart' show trKey;
import '../models/avatar_look.dart';
import '../models/user_data.dart';
import '../services/avatar_service.dart';
import '../services/locale_service.dart';
import '../services/plus_service.dart';
import '../theme/fonts.dart';
import '../widgets/app_sheet.dart';
import '../widgets/avatar/avatar_view.dart';
import '../widgets/avatar/days_rooms_view.dart';
import '../widgets/color_picker_sheet.dart';
import '../widgets/common/app_dialog.dart';
import '../widgets/common/coin_image.dart';
import 'plus_screen.dart';

/// Редактор аватара для виджета «Дни вместе» (13.12.2026).
///
/// Сверху — сам аватар (или двое, как на виджете), под ним лист выбора с
/// разделами «Причёска», «Лицо», «Одежда», «Украшения». Лист стоит на
/// полэкрана и тянется на весь экран: листаешь выбор — он растёт сам, тогда
/// аватар маленьким кружком в шапке. Примерять можно всё; платное отмечено
/// ценой и спрашивает оплату только при сохранении (раскладка платного — в
/// `avatar_look.dart`). Украшение выбирается касанием на большой картинке,
/// двигается пальцем, двумя пальцами крутится и растёт.
class AvatarEditorScreen extends StatefulWidget {
  final UserData userData;

  /// Пол — для образа по умолчанию у меня и у партнёра без аватара.
  final String myGender;
  final String partnerGender;

  /// Пара, в которой можно подарить поцелуй партнёру. Пусто — без пары.
  final String groupId;

  /// Цвета комнаток для вида «На виджете» (как в «Чем заняты»). null — тема.
  final Color? myWall;
  final Color? partnerWall;

  const AvatarEditorScreen({
    super.key,
    required this.userData,
    required this.myGender,
    required this.partnerGender,
    required this.groupId,
    this.myWall,
    this.partnerWall,
  });

  @override
  State<AvatarEditorScreen> createState() => _AvatarEditorScreenState();
}

/// Увеличение на кнопке: какую точку аватара (доли холста) показать крупно.
class _Zoom {
  final Offset p;
  final double z;
  const _Zoom(this.p, this.z);
}

const _zoomEye = _Zoom(Offset(0.27, 0.55), 3.2);
const _zoomBrow = _Zoom(Offset(0.25, 0.5), 2.6);
const _zoomMouth = _Zoom(Offset(0.2, 0.66), 2.8);
const _zoomTop = _Zoom(Offset(0.44, 0.84), 2.0);
const _zoomHead = _Zoom(Offset(0.45, 0.45), 1.15);
// мужские чёлки выходят далеко вперёд за лоб — кадр шире
const _zoomHeadWide = _Zoom(Offset(0.4, 0.42), 0.95);

class _AvatarEditorScreenState extends State<AvatarEditorScreen> with TickerProviderStateMixin {
  late AvatarLook _look;
  late final AvatarLook _start;
  late final TabController _tabs;
  bool _widgetView = false;
  String? _editing;
  bool _busy = false;
  int? _prevCacheBytes;

  // Лист выбора: стоит на [_sheetMin] (картинка над ним видна), тянется до
  // всего экрана. [_fade] — мягкая смена содержимого при смене раздела.
  final DraggableScrollableController _sheet = DraggableScrollableController();
  ScrollController? _sheetScroll;
  double _sheetMin = 0.5;
  late final AnimationController _fade;
  int _shownTab = 0;

  UserData get _ud => widget.userData;
  bool get _plus => PlusService.instance.active;

  AvatarLook get _partnerLook =>
      AvatarService.instance.partner ??
      AvatarLook.defaultFor(widget.partnerGender.isNotEmpty ? widget.partnerGender : (widget.myGender == 'female' ? 'male' : 'female'));

  @override
  void initState() {
    super.initState();
    final svc = AvatarService.instance;
    _start = svc.mine ?? AvatarLook.defaultFor(widget.myGender == 'male' ? 'male' : 'female');
    _look = _start;
    _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 220), value: 1);
    _tabs = TabController(length: 4, vsync: this)..addListener(_onTab);
    // Кнопки выбора — те же слои крупным планом. Пока редактор открыт,
    // картинкам даём больше памяти, иначе при листании они вытесняют друг друга.
    final cache = PaintingBinding.instance.imageCache;
    _prevCacheBytes = cache.maximumSizeBytes;
    cache.maximumSizeBytes = math.max(cache.maximumSizeBytes, 260 << 20);
    _ud.addListener(_onData);
    PlusService.instance.addListener(_onData);
    // Вещи приходят каталогом и после открытия редактора — разделы обновятся.
    AvatarCatalog.instance.addListener(_onData);
  }

  void _onData() {
    if (mounted) setState(() {});
  }

  /// Новый раздел — с начала списка и с мягким появлением.
  void _onTab() {
    if (_tabs.index == _shownTab) return;
    _shownTab = _tabs.index;
    final sc = _sheetScroll;
    if (sc != null && sc.hasClients && sc.offset > 0) sc.jumpTo(0);
    _fade.forward(from: 0);
    setState(() {});
  }

  /// Смахивание по листу вбок — соседний раздел.
  void _swipeTab(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v.abs() < 300) return;
    final next = _tabs.index + (v < 0 ? 1 : -1);
    if (next >= 0 && next < _tabs.length) _tabs.animateTo(next);
  }

  /// Насколько лист раскрыт сверх половины: 0 — на полэкрана, 1 — весь экран.
  double get _openT {
    if (!_sheet.isAttached || _sheetMin >= 1) return 0;
    return ((_sheet.size - _sheetMin) / (1 - _sheetMin)).clamp(0.0, 1.0);
  }

  void _sheetTo(double size) {
    if (!_sheet.isAttached) return;
    _sheet.animateTo(size, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _ud.removeListener(_onData);
    PlusService.instance.removeListener(_onData);
    AvatarCatalog.instance.removeListener(_onData);
    final cache = PaintingBinding.instance.imageCache;
    if (_prevCacheBytes != null) cache.maximumSizeBytes = _prevCacheBytes!;
    _tabs.dispose();
    _fade.dispose();
    _sheet.dispose();
    super.dispose();
  }

  void _set(AvatarLook l) {
    HapticFeedback.selectionClick();
    setState(() => _look = l);
  }

  // ── сохранение и оплата ────────────────────────────────────────────────────

  List<AvatarItem> get _unpaid => unpaidItems(_look, owned: _ud.ownedFeatures, plus: _plus);
  int get _coinsDue => _unpaid.where((e) => e.kind == PriceKind.coins).fold(0, (s, e) => s + avatarItemPrice(e).coins);
  bool get _needsPlus => _unpaid.any((e) => e.kind == PriceKind.plus);

  Future<void> _save() async {
    if (_busy) return;
    final cs = Theme.of(context).colorScheme;
    if (_needsPlus) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlusScreen(scheme: cs)));
      return;
    }
    final due = _unpaid.where((e) => e.kind == PriceKind.coins).toList();
    if (due.isNotEmpty) {
      if (_ud.coins < _coinsDue) {
        _toast(trKey('ava.notEnough'));
        return;
      }
      setState(() => _busy = true);
      for (final it in due) {
        final ok = await _ud.purchaseFeature(it.featureKey);
        if (!ok) {
          if (mounted) setState(() => _busy = false);
          _toast(trKey('ava.buyFailed'));
          return;
        }
      }
    }
    setState(() => _busy = true);
    await AvatarService.instance.save(_look);
    if (!mounted) return;
    setState(() => _busy = false);
    HapticFeedback.mediumImpact();
    _toast(trKey('ava.saved'));
    Navigator.of(context).pop(true);
  }

  /// Одна платная вещь даром: выбрать из тех, что сейчас в образе и не куплены.
  Future<void> _takeGift() async {
    final items = _unpaid.where((e) => e.kind == PriceKind.coins).toList();
    if (items.isEmpty) return;
    final cs = Theme.of(context).colorScheme;
    final picked = await showAppSheet<AvatarItem>(
      context,
      builder: (ctx) => SheetScaffold(
        title: trKey('ava.firstFree'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trKey('ava.firstFreeText'), style: AppFonts.onest(size: 14, color: cs.onSurfaceVariant, height: 1.4)),
              const SizedBox(height: 12),
              for (final it in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(width: 48, height: 48, child: _zoomed(_lookWith(it), _zoomFor(it), radius: 14)),
                  title: Text(_itemName(it), style: AppFonts.onest(size: 15, weight: 600, color: cs.onSurface)),
                  trailing: _PriceChip(price: avatarItemPrice(it), struck: true),
                  onTap: () => Navigator.of(ctx).pop(it),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    final ok = await _ud.claimAvatarGift(picked.featureKey);
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(ok ? '${_itemName(picked)} ✓' : trKey('ava.buyFailed'));
  }

  Future<void> _giftKiss() async {
    if (widget.groupId.isEmpty || _busy) return;
    if (_ud.coins < 30) {
      _toast(trKey('ava.notEnough'));
      return;
    }
    setState(() => _busy = true);
    final r = await _ud.giftAvatarKiss(widget.groupId);
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(switch (r) {
      'ok' || 'already' => trKey('ava.kissSent'),
      'insufficient' => trKey('ava.notEnough'),
      _ => trKey('ava.buyFailed'),
    });
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  Future<bool> _confirmLeave() async {
    if (_look == _start) return true;
    return AppDialog.confirm(
      context,
      title: trKey('ava.leaveTitle'),
      message: trKey('ava.tryHint'),
      confirmLabel: trKey('ava.leave'),
      cancelLabel: trKey('ava.stay'),
    );
  }

  // ── вид ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final changed = _look != _start;
    return PopScope(
      canPop: !changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: cs.surface,
        appBar: AppBar(
          backgroundColor: cs.surface,
          surfaceTintColor: Colors.transparent,
          title: _title(cs),
          actions: [_CoinsBadge(coins: _ud.coins), const SizedBox(width: 12)],
        ),
        bottomNavigationBar: _bottomBar(cs),
        body: LayoutBuilder(builder: (context, c) {
          final h = c.maxHeight;
          // картинка — чуть меньше половины, остальное лист выбора
          final previewH = math.min(h * 0.46, 420.0);
          _sheetMin = ((h - previewH) / h).clamp(0.35, 0.9);
          return Stack(
            children: [
              Positioned(left: 0, right: 0, top: 0, height: previewH, child: _preview(cs)),
              Align(
                alignment: Alignment.bottomCenter,
                child: DraggableScrollableSheet(
                  // Лист не шире себя: прозрачная часть не должна перехватывать
                  // касания по картинке над ним.
                  expand: false,
                  controller: _sheet,
                  initialChildSize: _sheetMin,
                  minChildSize: _sheetMin,
                  maxChildSize: 1,
                  snap: true,
                  snapAnimationDuration: const Duration(milliseconds: 300),
                  builder: (context, sc) {
                    _sheetScroll = sc;
                    return _sheetBody(cs, sc);
                  },
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  /// Заголовок; когда лист раскрыт на весь экран, рядом встаёт аватар
  /// кружком — видно, что выбрано, и нажатие опускает лист обратно.
  Widget _title(ColorScheme cs) => AnimatedBuilder(
        animation: _sheet,
        builder: (context, _) {
          final t = Curves.easeOut.transform(((_openT - 0.5) * 2).clamp(0.0, 1.0));
          return Row(children: [
            Flexible(
              child: Text(trKey('ava.title'),
                  overflow: TextOverflow.ellipsis, style: AppFonts.unbounded(size: 20, weight: 700, color: cs.onSurface)),
            ),
            if (t > 0)
              ClipRect(
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: t,
                  child: Opacity(
                    opacity: t,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: GestureDetector(
                        onTap: () => _sheetTo(_sheetMin),
                        child: SizedBox.square(dimension: 40, child: _zoomed(_look, _zoomHead, radius: 20)),
                      ),
                    ),
                  ),
                ),
              ),
          ]);
        },
      );

  /// Лист выбора: ручка и вкладки прилипают сверху, под ними раздел.
  /// Тянешь ручку или листаешь выбор — лист растёт до всего экрана.
  Widget _sheetBody(ColorScheme cs, ScrollController sc) {
    final narrow = MediaQuery.sizeOf(context).width < 380;
    final head = ColoredBox(
      color: cs.surfaceContainerLow,
      child: Column(children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _sheetTo(_openT > 0.5 ? _sheetMin : 1),
          child: SizedBox(
            height: 22,
            child: Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: cs.onSurfaceVariant.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(2)),
              ),
            ),
          ),
        ),
        TabBar(
          controller: _tabs,
          isScrollable: true,
          // на узком экране вкладки листаются с начала, а не обрезаются по краям
          tabAlignment: narrow ? TabAlignment.start : TabAlignment.center,
          labelStyle: AppFonts.onest(size: 15, weight: 700),
          unselectedLabelStyle: AppFonts.onest(size: 15, weight: 500),
          tabs: [
            Tab(text: trKey('ava.tabHair')),
            Tab(text: trKey('ava.tabFace')),
            Tab(text: trKey('ava.tabClothes')),
            Tab(text: trKey('ava.tabAcc')),
          ],
        ),
      ]),
    );
    final sections = switch (_tabs.index) {
      0 => _hairTab(cs),
      1 => _faceTab(cs),
      2 => _clothesTab(cs),
      _ => _accTab(cs),
    };
    return Material(
      color: cs.surfaceContainerLow,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      clipBehavior: Clip.antiAlias,
      child: GestureDetector(
        onHorizontalDragEnd: _swipeTab,
        child: CustomScrollView(
          controller: sc,
          slivers: [
            SliverPersistentHeader(pinned: true, delegate: _SheetHead(height: 22 + 48, child: head)),
            SliverFadeTransition(
              opacity: CurvedAnimation(parent: _fade, curve: Curves.easeOutCubic),
              sliver: SliverList(delegate: SliverChildListDelegate(sections)),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  Widget _preview(ColorScheme cs) {
    final accMode = _tabs.index == 3 && _look.acc.isNotEmpty && !_widgetView;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(children: [
        Expanded(child: LayoutBuilder(builder: (context, c) => _previewBox(cs, c.maxHeight, accMode))),
        const SizedBox(height: 8),
        // переключатель вида — под картинкой, чтобы не закрывать причёску
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            textStyle: WidgetStatePropertyAll(AppFonts.onest(size: 13, weight: 600)),
          ),
          segments: [
            ButtonSegment(value: false, icon: const Icon(Icons.face_rounded, size: 18), label: Text(trKey('ava.viewAvatar'))),
            ButtonSegment(value: true, icon: const Icon(Icons.widgets_rounded, size: 18), label: Text(trKey('ava.viewWidget'))),
          ],
          selected: {_widgetView},
          onSelectionChanged: (s) => setState(() => _widgetView = s.first),
        ),
      ]),
    );
  }

  Widget _previewBox(ColorScheme cs, double h, bool accMode) {
    return Container(
        height: h,
        decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: _widgetView
                    // как на столе: две комнатки, кружок с сердцем на стыке
                    ? Align(
                        key: const ValueKey('w'),
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: DaysRoomsView(
                            me: _look,
                            partner: _partnerLook,
                            myWall: widget.myWall ?? cs.primaryContainer,
                            partnerWall: widget.partnerWall ?? cs.tertiaryContainer,
                            days: '',
                            unit: '',
                          ),
                        ),
                      )
                    // торс на нижнем крае, над макушкой — место для пучка и кока
                    : Align(
                        key: const ValueKey('a'),
                        alignment: Alignment.bottomCenter,
                        child: SizedBox.square(
                          dimension: h / (1 - kAvatarHairBounds.top),
                          child: accMode
                              ? _dragArea(h / (1 - kAvatarHairBounds.top))
                              : AvatarView(look: _look, flip: true),
                        ),
                      ),
              ),
            ),
            if (_widgetView && AvatarService.instance.partner == null)
              Positioned(
                left: 16,
                right: 16,
                top: 14,
                child: Text(trKey('ava.partnerDefault'),
                    style: AppFonts.onest(size: 12, color: cs.onSurfaceVariant), textAlign: TextAlign.center),
              ),
          ],
        ),
    );
  }

  String get _editingAcc => _editing != null && _look.acc.contains(_editing) ? _editing! : _look.acc.first;

  /// Середина украшения на картинке, доли стороны. «Я» отражён — по
  /// горизонтали зеркально.
  Offset _accCenter(String a) {
    final o = avatarAccOrigin(a);
    final p = _look.posOf(a);
    return Offset(1 - (o.dx + p.x), o.dy + p.y);
  }

  /// Какое надетое украшение ближе всего к пальцу.
  String _accNear(Offset local, double side) {
    final q = local / side;
    var best = _look.acc.first;
    var bestD = double.infinity;
    for (final a in _look.acc) {
      final d = (_accCenter(a) - q).distanceSquared;
      if (d < bestD) {
        bestD = d;
        best = a;
      }
    }
    return best;
  }

  // Касание выбирает ближайшее украшение, палец его двигает, два пальца
  // крутят и меняют размер. Аватар «я» отражён: сдвиг по горизонтали — с
  // обратным знаком.
  double _r0 = 0, _s0 = 1;
  Widget _dragArea(double side) {
    final key = _editingAcc;
    final c = _accCenter(key);
    final ring = side * 0.2 * _look.posOf(key).s;
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        HapticFeedback.selectionClick();
        setState(() => _editing = _accNear(d.localPosition, side));
      },
      onScaleStart: (d) {
        final k = _accNear(d.localFocalPoint, side);
        if (k != _editing) HapticFeedback.selectionClick();
        _editing = k;
        final p = _look.posOf(k);
        _r0 = p.r;
        _s0 = p.s;
      },
      onScaleUpdate: (d) {
        final k = _editingAcc;
        final p = _look.posOf(k);
        final next = p.copyWith(
          x: (p.x - d.focalPointDelta.dx / side).clamp(-0.5, 0.5),
          y: (p.y + d.focalPointDelta.dy / side).clamp(-0.5, 0.5),
          r: d.pointerCount > 1 ? (_r0 - d.rotation * 180 / math.pi).clamp(-180.0, 180.0) : p.r,
          s: d.pointerCount > 1 ? (_s0 * d.scale).clamp(0.4, 1.8) : p.s,
        );
        setState(() => _look = _look.copyWith(pos: {..._look.pos, k: next}));
      },
      child: Stack(children: [
        Positioned.fill(child: AvatarView(look: _look, flip: true)),
        // кольцо — какое украшение сейчас двигается
        if (_look.acc.length > 1)
          Positioned(
            left: c.dx * side - ring / 2,
            top: c.dy * side - ring / 2,
            width: ring,
            height: ring,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: cs.primary.withValues(alpha: 0.6), width: 2),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _bottomBar(ColorScheme cs) {
    final due = _coinsDue;
    final giftable = !_ud.avatarGiftUsed && _unpaid.any((e) => e.kind == PriceKind.coins);
    final label = _needsPlus
        ? trKey('ava.plusOpen')
        : due > 0
            ? trKey('ava.buyAndSave').replaceAll('{n}', '$due')
            : trKey('ava.save');
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          border: Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_needsPlus)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(trKey('ava.plusNeeded'), style: AppFonts.onest(size: 13, color: cs.onSurfaceVariant)),
              )
            else if (giftable)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(Icons.redeem_rounded, size: 20, color: cs.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(trKey('ava.firstFree'), style: AppFonts.onest(size: 13, weight: 600, color: cs.onSurface))),
                    TextButton(onPressed: _busy ? null : _takeGift, child: Text(trKey('ava.firstFreeTake'))),
                  ],
                ),
              )
            else if (_unpaid.isEmpty && _look == _start && AvatarService.instance.mine == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(trKey('ava.tryHint'), style: AppFonts.onest(size: 13, color: cs.onSurfaceVariant)),
              ),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _busy ? null : _save,
                style: FilledButton.styleFrom(shape: const StadiumBorder()),
                child: _busy
                    ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (due > 0 && !_needsPlus) ...[
                            const CoinImage(side: 24, animated: false),
                            const SizedBox(width: 6),
                          ],
                          Flexible(child: Text(label, style: AppFonts.onest(size: 16, weight: 700), overflow: TextOverflow.ellipsis)),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── разделы ────────────────────────────────────────────────────────────────

  Widget _section(ColorScheme cs, String title, Widget child, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(title, style: AppFonts.onest(size: 13, weight: 700, letterSpacing: 0.3, color: cs.onSurfaceVariant))),
              if (trailing != null) trailing,
            ]),
            const SizedBox(height: 10),
            child,
          ],
        ),
      );

  List<Widget> _list(List<Widget> children) => children;

  List<Widget> _hairTab(ColorScheme cs) {
    final cat = AvatarCatalog.instance;
    // Чёлка × затылок: текущие или по умолчанию.
    final combo = RegExp(r'^(f\d+)(b\d+)$').firstMatch(_look.hair);
    final lego = combo != null && cat.hairItem(_look.hair) == null;
    final front = lego ? combo[1]! : 'f5';
    final back = lego ? combo[2]! : 'b4';
    // Мужские чёлки идут только со своим затылком — готовые причёски. У парня
    // этот раздел первым.
    final maleSection = _section(cs, trKey('ava.male'), _tiles([
      for (final m in cat.items('male'))
        _tile(_nm(m), _look.copyWith(hair: m.key), selected: _look.hair == m.key, item: AvatarItem.hair(m.key), zoom: _zoomHeadWide),
    ]));
    return _list([
      if (widget.myGender == 'male') maleSection,
      _section(cs, trKey('ava.front'), _tiles([
        for (final f in cat.items('front'))
          _tile(_nm(f), _look.copyWith(hair: '${f.key}$back'), selected: lego && f.key == front, item: AvatarItem.hair('${f.key}$back'), zoom: _zoomHead, priceOverride: const AvatarPrice.free()),
      ])),
      _section(cs, trKey('ava.back'), _tiles([
        for (final b in cat.items('back'))
          _tile(_nm(b), _look.copyWith(hair: '$front${b.key}'), selected: lego && b.key == back, item: AvatarItem.hair('$front${b.key}'), zoom: _zoomHead),
      ])),
      _section(cs, trKey('ava.whole'), _tiles([
        for (final w in cat.items('whole'))
          _tile(_nm(w), _look.copyWith(hair: w.key), selected: _look.hair == w.key, item: AvatarItem.hair(w.key), zoom: _zoomHead),
      ])),
      if (widget.myGender != 'male') maleSection,
      _section(cs, trKey('ava.hairColor'), _swatches(kAvatarHairColors, _look.hairColor, (c) => _look.copyWith(hairColor: c),
          plusFrom: kAvatarHairFree)),
    ]);
  }

  List<Widget> _faceTab(ColorScheme cs) {
    return _list([
      _section(cs, trKey('ava.skin'), _swatches(kAvatarSkins, kAvatarSkins[_look.skin], (c) => _look.copyWith(skin: kAvatarSkins.indexOf(c)), custom: false)),
      _section(cs, trKey('ava.eyes'), _tiles([
        for (final e in AvatarCatalog.instance.items('eye'))
          // «Прежние» (ключ old) — глаза картинкой на цвет, в образе это null
          _tile(_nm(e), e.key == 'old' ? _look.copyWith(clearEyeShape: true) : _look.copyWith(eyeShape: e.key),
              selected: (_look.eyeShape ?? 'old') == e.key, zoom: _zoomEye),
      ])),
      // У «Прежних» глаз синяк нарисован в самой картинке.
      if (_look.eyeShape != null)
        _section(cs, trKey('ava.bags'), _tiles([
          _tile(trKey('ava.bagsOff'), _look.copyWith(bags: false), selected: !_look.bags, zoom: _zoomEye),
          _tile(trKey('ava.bagsOn'), _look.copyWith(bags: true), selected: _look.bags, zoom: _zoomEye),
        ])),
      _section(cs, trKey('ava.eyeColor'), _swatches(kAvatarEyeColors, _look.eyeColor, (c) => _look.copyWith(eyeColor: c),
          plusFrom: kAvatarEyeFree, eye: true)),
      if (_look.eyeShape != null)
        _section(cs, trKey('ava.brows'), _tiles([
          for (final b in AvatarCatalog.instance.items('brow'))
            _tile(_nm(b), _look.copyWith(brow: b.key), selected: _look.brow == b.key, zoom: _zoomBrow),
          _tile(trKey('ava.noBrows'), _look.copyWith(clearBrow: true), selected: _look.brow == null, zoom: _zoomBrow),
        ])),
      _section(cs, trKey('ava.mouth'), _tiles([
        _tile(trKey('ava.smile'), _look.copyWith(mouth: true, clearMouthShape: true),
            selected: _look.mouth && _look.mouthShape == null, zoom: _zoomMouth),
        for (final m in AvatarCatalog.instance.items('mouth'))
          _tile(_nm(m), _look.copyWith(mouth: true, mouthShape: m.key),
              selected: _look.mouth && _look.mouthShape == m.key, zoom: _zoomMouth),
        _tile(trKey('ava.noMouth'), _look.copyWith(mouth: false), selected: !_look.mouth, zoom: _zoomMouth),
      ])),
    ]);
  }

  List<Widget> _clothesTab(ColorScheme cs) {
    return _list([
      _section(cs, trKey('ava.tabClothes'), _tiles([
        _tile(trKey('ava.noTop'), _look.copyWith(clearTop: true), selected: _look.top == null, zoom: _zoomTop),
        for (final t in AvatarCatalog.instance.items('top'))
          _tile(_nm(t), _look.copyWith(top: t.key), selected: _look.top == t.key, item: AvatarItem.top(t.key), zoom: _zoomTop),
      ])),
      _section(cs, trKey('ava.clothColor'), _swatches(kAvatarClothColors, _look.clothColor, (c) => _look.copyWith(clothColor: c),
          plusFrom: kAvatarClothColors.length)),
    ]);
  }

  List<Widget> _accTab(ColorScheme cs) {
    final worn = _look.acc;
    final editing = worn.isEmpty ? null : _editingAcc;
    final hasKiss = _ud.ownsFeature('ava:acc_kiss');
    return _list([
      _section(cs, trKey('ava.tabAcc'), _tiles([
        for (final item in AvatarCatalog.instance.items('acc'))
          _tile(
            _nm(item),
            // на кнопке — только это украшение, крупно там, где оно сидит
            _look.copyWith(acc: [item.key], pos: {if (_look.pos[item.key] != null) item.key: _look.pos[item.key]!}),
            selected: worn.contains(item.key),
            item: AvatarItem.acc(item.key),
            // поверх волос (очки) — чуть шире, видно лицо вокруг
            zoom: _Zoom(avatarAccOrigin(item.key), item.overHair ? 2.4 : 2.6),
            onTap: () {
              final a = item.key;
              // Вещь-подарок (поцелуй) надевается, только если её подарили.
              if (item.gift && !_ud.ownsFeature(item.featureKey) && !worn.contains(a)) {
                _toast(trKey('ava.giftOnly'));
                return;
              }
              final on = worn.contains(a);
              _set(_look.copyWith(acc: on ? (List.of(worn)..remove(a)) : [...worn, a]));
              if (!on) {
                setState(() => _editing = a);
                // надел — лист опускается, чтобы украшение было видно и его
                // можно было сразу подвинуть на картинке
                if (_openT > 0.05) _sheetTo(_sheetMin);
              }
            },
          ),
      ])),
      if (editing != null)
        _section(
          cs,
          '${trKey('ava.position')} · ${_nmOf('acc', editing)}',
          _positionEditor(cs, editing),
        ),
      if (widget.groupId.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _giftKiss,
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: const StadiumBorder()),
            icon: const Icon(Icons.favorite_rounded),
            label: Text(trKey('ava.giftKiss').replaceAll('{n}', '30')),
          ),
        ),
      if (hasKiss)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: Text(trKey('ava.kissGot'), style: AppFonts.onest(size: 13, color: cs.primary, weight: 600)),
        ),
    ]);
  }

  Widget _positionEditor(ColorScheme cs, String key) {
    final p = _look.posOf(key);
    void put(AccPos n) => setState(() => _look = _look.copyWith(pos: {..._look.pos, key: n}));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _slider(cs, trKey('ava.rotate'), p.r, -180, 180, '${p.r.round()}°', (v) => put(p.copyWith(r: v))),
        _slider(cs, trKey('ava.size'), p.s, 0.4, 1.8, '${(p.s * 100).round()}%', (v) => put(p.copyWith(s: v))),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilterChip(
            label: Text(trKey('ava.flip')),
            avatar: const Icon(Icons.flip_rounded, size: 18),
            selected: p.f,
            onSelected: (v) => put(p.copyWith(f: v)),
          ),
          ActionChip(
            label: Text(trKey('ava.resetPos')),
            avatar: const Icon(Icons.restart_alt_rounded, size: 18),
            onPressed: () => put(AccPos.zero),
          ),
        ]),
        const SizedBox(height: 8),
        Text(trKey('ava.dragHint'), style: AppFonts.onest(size: 13, color: cs.onSurfaceVariant)),
      ],
    );
  }

  Widget _slider(ColorScheme cs, String label, double v, double min, double max, String shown, ValueChanged<double> on) => Row(
        children: [
          SizedBox(width: 84, child: Text(label, style: AppFonts.onest(size: 14, weight: 500, color: cs.onSurface))),
          Expanded(child: Slider(value: v.clamp(min, max), min: min, max: max, onChanged: on)),
          SizedBox(
            width: 52,
            child: Text(shown, textAlign: TextAlign.right, style: AppFonts.onest(size: 13, color: cs.onSurfaceVariant)),
          ),
        ],
      );

  // ── кнопки выбора ──────────────────────────────────────────────────────────

  Widget _tiles(List<Widget> tiles) => LayoutBuilder(builder: (context, c) {
        // кнопки поровну на всю ширину, не меньше 92 точек
        final n = math.max(3, (c.maxWidth / 100).floor());
        final w = (c.maxWidth - (n - 1) * 10) / n;
        return Wrap(spacing: 10, runSpacing: 12, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
      });

  Widget _tile(String name, AvatarLook l,
      {required bool selected, AvatarItem? item, _Zoom zoom = _zoomHead, AvatarPrice? priceOverride, VoidCallback? onTap}) {
    final cs = Theme.of(context).colorScheme;
    final price = priceOverride ?? (item == null ? const AvatarPrice.free() : avatarItemPrice(item));
    final owned = item != null && (_ud.ownsFeature(item.featureKey));
    final showPrice = price.kind != PriceKind.free && !owned && !(price.kind == PriceKind.plus && _plus);
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap ?? () => _set(l),
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: selected ? cs.primary : cs.outlineVariant.withValues(alpha: 0.6), width: selected ? 3 : 1.5),
              ),
              padding: const EdgeInsets.all(3),
              child: AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _zoomed(l, zoom, hideHair: item != null && item.type == 'acc' && const {'hoop', 'cross', 'studs'}.contains(item.id)),
                    if (showPrice) Positioned(top: 4, right: 4, child: _PriceChip(price: price)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.onest(size: 12, weight: selected ? 700 : 500, color: selected ? cs.primary : cs.onSurface, height: 1.2)),
          ],
        ),
      ),
    );
  }

  /// Аватар крупным планом: точка [z.p] в середину, увеличение [z.z].
  /// «Я» отражён, как на виджете, поэтому точка по горизонтали зеркальная.
  Widget _zoomed(AvatarLook l, _Zoom z, {double radius = 16, bool hideHair = false}) {
    final cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: cs.surfaceContainerHigh,
        child: LayoutBuilder(builder: (context, c) {
          final side = c.maxWidth * z.z;
          final px = 1 - z.p.dx;
          return Stack(clipBehavior: Clip.hardEdge, children: [
            Positioned(
              left: c.maxWidth / 2 - px * side,
              top: c.maxHeight / 2 - z.p.dy * side,
              width: side,
              height: side,
              child: AvatarView(look: l, flip: true, hideHair: hideHair),
            ),
          ]);
        }),
      ),
    );
  }

  Widget _swatches(List<Color> list, Color current, AvatarLook Function(Color) apply,
      {bool custom = true, int? plusFrom, bool eye = false}) {
    final cs = Theme.of(context).colorScheme;
    final inList = list.any((c) => c.toARGB32() == current.toARGB32());
    Widget dot(Color c, {required bool selected, required bool plus, VoidCallback? onTap, Widget? child}) => Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: selected ? cs.primary : cs.outlineVariant, width: selected ? 3 : 1.5),
                  ),
                  padding: const EdgeInsets.all(3),
                  child: child ??
                      DecoratedBox(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: eye ? Colors.white : c),
                        child: eye
                            ? Padding(
                                padding: const EdgeInsets.all(8),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(shape: BoxShape.circle, color: c, border: Border.all(color: const Color(0xFF3C1818), width: 2.5)),
                                ),
                              )
                            : null,
                      ),
                ),
                if (plus && !_plus)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(color: cs.tertiaryContainer, shape: BoxShape.circle),
                      child: Icon(Icons.add_rounded, size: 12, color: cs.onTertiaryContainer),
                    ),
                  ),
              ]),
            ),
          ),
        );
    return Wrap(spacing: 10, runSpacing: 10, children: [
      for (var i = 0; i < list.length; i++)
        dot(list[i],
            selected: list[i].toARGB32() == current.toARGB32(),
            plus: plusFrom != null && i >= plusFrom,
            onTap: () => _set(apply(list[i]))),
      if (custom)
        dot(current,
            selected: !inList,
            plus: true,
            onTap: () async {
              final c = await showColorPickerSheet(context: context, initial: current);
              if (c != null && mounted) _set(apply(Color(0xFF000000 | (c.toARGB32() & 0xFFFFFF))));
            },
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: inList
                    ? const SweepGradient(colors: [
                        Color(0xFFE85A5A), Color(0xFFE8C35A), Color(0xFF6FC46A), Color(0xFF5AB4E8),
                        Color(0xFF8A5AE8), Color(0xFFE85AB4), Color(0xFFE85A5A),
                      ])
                    : null,
                color: inList ? null : current,
              ),
              child: inList ? const Icon(Icons.colorize_rounded, size: 18, color: Colors.white) : null,
            )),
    ]);
  }

  AvatarLook _lookWith(AvatarItem it) => switch (it.type) {
        'hair' => _look.copyWith(hair: it.id),
        'top' => _look.copyWith(top: it.id),
        'acc' => _look.copyWith(acc: [it.id]),
        _ => _look,
      };

  _Zoom _zoomFor(AvatarItem it) => switch (it.type) {
        'top' => _zoomTop,
        'acc' => _zoomEye,
        _ => _zoomHead,
      };

  String _itemName(AvatarItem it) {
    final cat = AvatarCatalog.instance;
    return switch (it.type) {
      // за причёску «чёлка × затылок» платят затылком — его и называем
      'hair' => cat.hairItem(it.id) != null ? _nm(cat.hairItem(it.id)!) : _nmOf('back', cat.backOf(it.id) ?? it.id),
      'top' => _nmOf('top', it.id),
      'acc' => _nmOf('acc', it.id),
      _ => trKey('ava.ownColor'),
    };
  }
}

/// Название вещи: из записи каталога на языке приложения, иначе строка
/// словаря (у вшитых вещей названия живут там).
String _nm(AvatarCatalogItem i) =>
    i.nameFor(LocaleService.instance.language.code) ??
    trKey(switch (i.slot) {
      'male' => 'ava.m_${i.key}',
      'top' || 'acc' || 'eye' || 'brow' => 'ava.${i.slot}_${i.key}',
      _ => 'ava.${i.key}',
    });

String _nmOf(String slot, String key) {
  final i = AvatarCatalog.instance.find(slot, key);
  return i == null ? key : _nm(i);
}

/// Цена на кнопке: монеты, «Плюс» или «Подарок». [struck] — в листе подарка
/// цена зачёркнута.
class _PriceChip extends StatelessWidget {
  final AvatarPrice price;
  final bool struck;
  const _PriceChip({required this.price, this.struck = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (bg, fg, icon, text) = switch (price.kind) {
      PriceKind.coins => (cs.secondaryContainer, cs.onSecondaryContainer, null, '${price.coins}'),
      PriceKind.plus => (cs.tertiaryContainer, cs.onTertiaryContainer, Icons.add_circle_rounded, trKey('ava.chipPlus')),
      PriceKind.gift => (cs.primaryContainer, cs.onPrimaryContainer, Icons.favorite_rounded, trKey('ava.chipGift')),
      PriceKind.free => (cs.surface, cs.onSurface, Icons.check_rounded, ''),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 2, 7, 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        // монеты — монетой TY, как во всём приложении
        if (icon == null) const CoinImage(side: 16, animated: false) else Icon(icon, size: 12, color: fg),
        const SizedBox(width: 3),
        Text(text,
            style: AppFonts.onest(size: 11, weight: 700, color: fg).copyWith(
              decoration: struck ? TextDecoration.lineThrough : null,
            )),
      ]),
    );
  }
}

class _CoinsBadge extends StatelessWidget {
  final int coins;
  const _CoinsBadge({required this.coins});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
      decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const CoinImage(side: 26),
        const SizedBox(width: 4),
        Text('$coins', style: AppFonts.onest(size: 14, weight: 700, color: cs.onSecondaryContainer)),
      ]),
    );
  }
}

/// Прилипающая шапка листа выбора: ручка и вкладки.
class _SheetHead extends SliverPersistentHeaderDelegate {
  final double height;
  final Widget child;
  const _SheetHead({required this.height, required this.child});

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => child;

  @override
  bool shouldRebuild(_SheetHead old) => true;
}
