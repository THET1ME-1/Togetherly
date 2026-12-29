import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/chest.dart';
import '../../models/fair.dart';
import '../chest/chest_prize_image.dart';
import '../common/ambient_clock.dart';
import 'fair_words.dart';

/// Прилавок ярмарки целиком: перенос макета `fortune/fair/stall/page.html` из
/// мастерской. Все места — в точках макета 390×844, сцена растягивается под
/// экран одним масштабом ([fairFit]), рисунок лежит в `assets/fair/`.
///
/// Приз называет сервер ([play]): огонёк обходит места и встаёт на том, что
/// уже выпало. Сам прилавок ничего не разыгрывает.
class FairStage extends StatefulWidget {
  const FairStage({
    super.key,
    required this.state,
    required this.onOpen,
    required this.onBack,
    required this.onMore,
    required this.describe,
    this.play,
    this.busy = false,
    this.hint,
    this.canOpen = true,
    this.moreDot = false,
    this.tabs,
    this.extra,
    this.onExtra,
    this.onShown,
    this.onSettled,
    this.onMorning,
    this.plusText,
  });

  final FairState state;

  /// Ролик или запрос идёт: лампочки бегут, нажать нельзя.
  final bool busy;
  final bool canOpen;

  /// Строка под словом «Открыть»: «бесплатно», «за рекламу», «из копилки».
  final String? hint;
  final VoidCallback onOpen, onBack, onMore;
  final bool moreDot;

  /// Переключатель «Ярмарка | Гадание»; null — гадание закрыто.
  final Widget? tabs;

  /// Что выпало. Новый номер — новый розыгрыш.
  final FairPlay? play;

  /// Вид, название и пояснение приза.
  final (String, String, String) Function(ChestPrize) describe;

  /// Вторая кнопка под выигрышем («Подарить», «Надеть»); вернула true —
  /// карточка закрывается.
  final String? extra;
  final Future<bool> Function()? onExtra;

  /// Приз показан; карточка закрыта и место пора менять; наступил новый день.
  final VoidCallback? onShown, onSettled, onMorning;

  /// Пояснение к билету в окне; null — билета в окне нет.
  final String? plusText;

  @override
  State<FairStage> createState() => _FairStageState();
}

class FairPlay {
  const FairPlay(this.run, this.cell, this.prize);

  final int run;

  /// −1 — выпал Togetherly+, −2 — место неизвестно (повтор старого открытия).
  final int cell;
  final ChestPrize prize;
}

/// Масштаб и место сцены: от кнопок сверху до большой кнопки внизу всё
/// помещается между строкой состояния и нижним краем.
({double k, double left, double top}) fairFit(Size size, EdgeInsets pad) {
  const from = 30.0, to = 856.0;
  final free = size.height - pad.top - math.max(pad.bottom, 6);
  final k = math.min(size.width / 390, free / (to - from));
  return (k: k, left: (size.width - 390 * k) / 2, top: pad.top + (free - (to - from) * k) / 2 - from * k);
}

const _ease = Cubic(.3, 0, .2, 1);
const _cream = Color(0xFFFFF4E0);

Widget _art(String name, {double? width, double? height, Animation<double>? opacity, BoxFit? fit}) => Image.asset(
  'assets/fair/$name.webp',
  width: width,
  height: height,
  fit: fit ?? BoxFit.fill,
  opacity: opacity,
  gaplessPlayback: true,
  filterQuality: FilterQuality.medium,
  excludeFromSemantics: true,
);

class _FairStageState extends State<FairStage> with TickerProviderStateMixin, AmbientTickerMixin {
  /// Что нарисовано сейчас: отстаёт от [FairStage.state], пока идут ставни.
  late FairState _shown = widget.state;

  /// Свёртки, которые ещё не развернулись после ставен.
  final Set<int> _wrapped = {};

  int? _hot, _done;
  bool _playing = false, _up = false, _won = false, _card = false;
  bool _acting = false;
  (String, String, String) _text = ('', '', '');
  Widget _big = const SizedBox.shrink();

  /// Откуда вылетел приз: сдвиг от места показа и доля его размера.
  Offset _from = Offset.zero;
  double _scale = 1;

  late final AnimationController _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 820));
  late final AnimationController _shut = AnimationController(vsync: this, duration: const Duration(milliseconds: 950));

  final ValueNotifier<double> _time = ValueNotifier(0), _lamp = ValueNotifier(0);
  late final AmbientTicker _tick = createAmbientTicker(_onTick);
  Timer? _clock;
  late DateTime _now = DateTime.now();

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 10), (_) {
      final now = DateTime.now(), morning = now.day != _now.day;
      setState(() => _now = now);
      if (morning) widget.onMorning?.call();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still ? _tick.stop() : _tick.start();
  }

  void _onTick(Duration t) {
    final s = t.inMicroseconds / 1e6;
    _lamp.value += (s - _time.value).clamp(0, .1) * (_playing || widget.busy ? 16 : .9);
    _time.value = s;
  }

  @override
  void didUpdateWidget(FairStage old) {
    super.didUpdateWidget(old);
    final play = widget.play;
    if (play != null && play.run != old.play?.run) {
      unawaited(_run(play));
    } else if (!identical(widget.state, old.state) && !_playing) {
      final newDay = widget.state.day != _shown.day && _shown.day.isNotEmpty && widget.state.day.isNotEmpty;
      newDay ? unawaited(_morning()) : _shown = widget.state;
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _fly.dispose();
    _shut.dispose();
    _time.dispose();
    _lamp.dispose();
    super.dispose();
  }

  Future<bool> _wait(int ms) async {
    await Future<void>.delayed(Duration(milliseconds: ms));
    return mounted;
  }

  // ── розыгрыш ──

  Future<void> _run(FairPlay play) async {
    _playing = true;
    final open = [for (var i = 0; i < 9; i++) if (_shown.cells[i].spot != FairSpot.parcel) i];
    final win = play.cell;
    if (!_still && open.isNotEmpty) {
      // Огонёк обходит места и плавно останавливается на выпавшем.
      final rnd = math.Random();
      final n = math.max(12, open.length * 2 + 4);
      final path = <int>[];
      for (var j = 0; j < n; j++) {
        final next = [for (final i in open) if (path.isEmpty || i != path.last) i];
        path.add(next.isEmpty ? open.first : next[rnd.nextInt(next.length)]);
      }
      if (win >= 0) {
        path[n - 1] = win;
        if (path[n - 2] == win && open.length > 1) {
          path[n - 2] = open.firstWhere((i) => i != win && i != path[n - 3], orElse: () => open.firstWhere((i) => i != win));
        }
      }
      for (var j = 0; j < n; j++) {
        setState(() => _hot = path[j]);
        unawaited(HapticFeedback.selectionClick());
        if (!await _wait((70 + 230 * math.pow(j / n, 2.6)).round())) return;
      }
    }
    setState(() => _hot = win >= 0 ? win : null);
    if (!await _wait(win >= 0 ? 380 : 120)) return;
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _text = widget.describe(play.prize);
      _big = ChestPrizeImage(play.prize, side: _bigSide(play.prize));
      _aim(win);
      _up = _won = true;
      _card = false;
    });
    if (_still) {
      _fly.value = 1;
    } else {
      unawaited(_fly.forward(from: 0));
      if (!await _wait(560)) return;
    }
    setState(() => _card = true);
    widget.onShown?.call();
  }

  void _aim(int cell) {
    if (cell >= 0) {
      final c = _cellRect(cell).topLeft + const Offset(53.5, 54.5);
      _from = c - const Offset(195, 340);
      _scale = 79 / 200;
    } else {
      _from = const Offset(0, 256 - 340);
      _scale = 142 / 200;
    }
  }

  static double _bigSide(ChestPrize p) => p.kind == ChestPrizeKind.frame || p.kind == ChestPrizeKind.wear ? 200 : 178;

  /// Карточку закрыли: у выигрыша место отмечается галочкой и меняется.
  Future<void> _close() async {
    if (_acting || !_card) return;
    final won = _won, cell = widget.play?.cell ?? -1;
    setState(() {
      _up = _card = _won = false;
      _hot = null;
      if (won && cell >= 0) _done = cell;
    });
    if (!won) return;
    if (cell >= 0 && !await _wait(_still ? 0 : 850)) return;
    widget.onSettled?.call();
    if (!mounted) return;
    setState(() {
      _playing = false;
      _done = null;
    });
    // Прилавок меняет родитель; он уже мог успеть перестроить нас раньше.
    _shown = widget.state;
    unawaited(HapticFeedback.selectionClick());
  }

  Future<void> _extra() async {
    if (_acting) return;
    setState(() => _acting = true);
    final ok = await widget.onExtra!();
    if (!mounted) return;
    setState(() => _acting = false);
    if (ok) await _close();
  }

  void _look(Widget big, (String, String, String) text) {
    if (_playing || widget.busy || _up) return;
    HapticFeedback.selectionClick();
    setState(() {
      _big = big;
      _text = text;
      _from = Offset.zero;
      _scale = .8;
      _up = _card = true;
    });
    _still ? _fly.value = 1 : _fly.forward(from: .4);
  }

  // ── утро: ставни вниз, товар другой, ставни вверх, свёртки разворачиваются ──

  Future<void> _morning() async {
    if (_still) {
      setState(() => _shown = widget.state);
      return;
    }
    _playing = true;
    await _shut.forward(from: 0);
    if (!mounted) return;
    unawaited(HapticFeedback.mediumImpact());
    final next = widget.state;
    setState(() {
      _wrapped
        ..clear()
        ..addAll([for (var i = 0; i < 9; i++) if (_shown.cells[i].spot == FairSpot.parcel && next.cells[i].spot != FairSpot.parcel) i]);
      _shown = next;
    });
    if (!await _wait(450)) return;
    await _shut.reverse();
    for (final i in _wrapped.toList()) {
      if (!await _wait(260)) return;
      unawaited(HapticFeedback.selectionClick());
      setState(() => _wrapped.remove(i));
    }
    if (!mounted) return;
    setState(() {
      _playing = false;
      _shown = widget.state;
    });
  }

  // ── вёрстка ──

  static Rect _cellRect(int i) => Rect.fromLTWH(29 + i % 3 * 112.5, 352 + (i ~/ 3) * 115.5, 107, 109);

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withNoTextScaling(
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest, pad = MediaQuery.viewPaddingOf(context);
          final f = fairFit(size, pad);
          Widget scene(List<Widget> children) => Positioned(
            left: f.left,
            top: f.top,
            width: 390 * f.k,
            height: 844 * f.k,
            child: FittedBox(
              fit: BoxFit.fill,
              clipBehavior: Clip.none,
              child: SizedBox(width: 390, height: 844, child: Stack(clipBehavior: Clip.none, children: children)),
            ),
          );
          return ClipRect(
            child: Stack(
              children: [
                const Positioned.fill(child: ColoredBox(color: Color(0xFF17070E))),
                // Планшет шире лавки: по бокам та же стена.
                Positioned.fill(
                  child: Image.asset('assets/fair/bg.webp', fit: BoxFit.cover, color: const Color(0xD92A0C18), colorBlendMode: BlendMode.srcATop, excludeFromSemantics: true),
                ),
                scene([
                  Positioned(left: -70, top: -90, child: RepaintBoundary(child: _art('bg', width: 530, height: 1030))),
                  Positioned(left: -70, top: 90, child: RepaintBoundary(child: _lights())),
                  Positioned(left: 104, top: 124, child: FairSign(trKey('fr.title'))),
                  if (widget.plusText != null) _plus(),
                  for (var i = 0; i < 9; i++) Positioned.fromRect(rect: _cellRect(i), child: _cell(i)),
                  _tickets(),
                  _when(),
                  _knob(),
                  _shutters(),
                ]),
                if (!_still) Positioned.fill(child: IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: FairSnow(_time))))),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: pad.top + 18,
                  child: const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x992A0C18), Color(0x002A0C18)]),
                      ),
                    ),
                  ),
                ),
                scene(_bar()),
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !_up,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _close,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 300),
                        opacity: _up ? .78 : 0,
                        child: const ColoredBox(color: kFairInk),
                      ),
                    ),
                  ),
                ),
                scene([_rays(), _prize(), _paper()]),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _lights() => SizedBox(
    width: 530,
    height: 80,
    child: ValueListenableBuilder(
      valueListenable: _time,
      builder: (context, t, _) {
        double on(double shift) => _still ? 1 : .56 + .44 * math.cos((t / 3.2 + shift) * 2 * math.pi);
        return Stack(
          children: [
            _art('on0', width: 530, height: 80, opacity: AlwaysStoppedAnimation(on(0))),
            _art('on1', width: 530, height: 80, opacity: AlwaysStoppedAnimation(on(.5))),
          ],
        );
      },
    ),
  );

  Widget _plus() {
    const ticket = ChestPrize(key: 'plus', kind: ChestPrizeKind.plus, weight: 0, tier: ChestTier.legendary);
    return Positioned(
      left: 124,
      top: 185,
      width: 142,
      height: 142,
      child: Semantics(
        button: true,
        label: 'Togetherly+',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _look(const ChestPrizeImage(ticket, side: 178), (trKey('chestTierTop'), 'Togetherly+', widget.plusText!)),
          child: ValueListenableBuilder(
            valueListenable: _time,
            child: const Center(child: ChestPrizeImage(ticket, side: 122)),
            builder: (context, t, child) {
              final u = _still ? 0.0 : (1 - math.cos(t / 5 * 2 * math.pi)) / 2;
              return Transform.translate(offset: Offset(0, -6 * u), child: Transform.rotate(angle: (-1.5 + 3 * u) * math.pi / 180, child: child));
            },
          ),
        ),
      ),
    );
  }

  Widget _cell(int i) {
    final c = _shown.cells[i];
    final wrapped = c.spot == FairSpot.parcel || _wrapped.contains(i);
    final parcel = 'p${(i + i ~/ 3) % 3}';
    final prize = c.prize;
    final Widget goods;
    if (wrapped) {
      goods = Stack(
        key: const ValueKey('parcel'),
        children: [
          Positioned(left: 12, top: 8, child: _art(parcel, width: 83, height: 83)),
          Positioned(
            left: 12,
            top: 80,
            width: 84,
            height: 27,
            child: Stack(
              children: [
                Positioned.fill(child: _art('tom')),
                Positioned(
                  left: 17,
                  right: 7,
                  top: 3,
                  bottom: 6,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(trKey('fr.tomorrow'), style: const TextStyle(fontFamily: 'Unbounded', fontSize: 10, fontWeight: FontWeight.w800, height: 1.2, color: kFairInk)),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    } else if (prize == null) {
      goods = const SizedBox.expand(key: ValueKey('empty'));
    } else {
      final coins = c.spot == FairSpot.coins;
      final side = coins ? 50.0 : (prize.kind == ChestPrizeKind.gift || prize.kind == ChestPrizeKind.badge ? 68.0 : 79.0);
      goods = Stack(
        key: ValueKey(coins ? 'coins' : prize.key),
        children: [
          Positioned(left: 14, top: coins ? 8 : 14, width: 79, height: coins ? 70 : 81, child: Center(child: ChestPrizeImage(prize, side: side, animated: false))),
          if (coins) Positioned(left: 0, right: 0, top: 72, child: Center(child: _outlined('+${prize.amount}', 15))),
        ],
      );
    }
    final hot = _hot == i, done = _done == i;
    const quick = Duration(milliseconds: 50), slow = Duration(milliseconds: 260);
    return Semantics(
      button: true,
      label: wrapped ? trKey('fr.parcelTitle') : (prize == null ? '' : widget.describe(prize).$2),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (wrapped) {
            _look(_art(parcel, width: 190, height: 190), (trKey('fr.parcel'), trKey('fr.parcelTitle'), trKey('fr.parcelText')));
          } else if (prize != null) {
            _look(ChestPrizeImage(prize, side: _bigSide(prize)), widget.describe(prize));
          }
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -6,
              top: -6,
              child: AnimatedOpacity(duration: hot ? quick : slow, opacity: hot ? 1 : 0, child: _art('lit', width: 120, height: 124)),
            ),
            Positioned.fill(
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 300),
                opacity: done ? .32 : 1,
                child: AnimatedScale(
                  duration: hot ? quick : slow,
                  scale: hot ? 1.07 : 1,
                  child: AnimatedSwitcher(
                    duration: Duration(milliseconds: _still ? 0 : 520),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: child.key == const ValueKey('parcel')
                          ? SlideTransition(position: Tween(begin: const Offset(0, -.24), end: Offset.zero).animate(a), child: child)
                          : ScaleTransition(scale: Tween(begin: .5, end: 1.0).animate(a), child: child),
                    ),
                    child: goods,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 19.5,
              top: 18,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 220),
                  opacity: done ? 1 : 0,
                  child: AnimatedScale(duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic, scale: done ? 1 : .4, child: _art('done', width: 68, height: 70)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _outlined(String text, double size, {Color fill = _cream, double stroke = 4.4}) {
    TextStyle style(Paint? p) => TextStyle(fontFamily: 'Unbounded', fontSize: size, fontWeight: FontWeight.w800, height: 1.1, color: p == null ? fill : null, foreground: p);
    return Stack(
      children: [
        Text(
          text,
          style: style(
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = stroke
              ..strokeJoin = StrokeJoin.round
              ..color = kFairInk,
          ),
        ),
        Text(text, style: style(null)),
      ],
    );
  }

  Widget _tickets() {
    final n = widget.state.perDay, left = widget.state.left;
    return Positioned(
      left: 31,
      top: 773,
      width: 82,
      child: Semantics(
        label: trKey('chestLeftChip').replaceAll('{n}', '$left').replaceAll('{m}', '$n'),
        child: Wrap(
          spacing: 2.5,
          children: [
            // Первый билет золотой: он бесплатный.
            for (var i = 0; i < n; i++) _art(i < n - left ? 't0' : (i == 0 ? 't2' : 't1'), width: 25, height: 21.9),
          ],
        ),
      ),
    );
  }

  Widget _when() {
    final left = DateTime(_now.year, _now.month, _now.day + 1).difference(_now).inMinutes;
    final text = left > 59
        ? trKey('fr.hm').replaceAll('{h}', '${left ~/ 60}').replaceAll('{m}', '${left % 60}')
        : trKey('fr.m').replaceAll('{m}', '${math.max(1, left)}');
    return Positioned(
      left: 269,
      top: 774,
      width: 100,
      height: 44,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          children: [
            Text(trKey('fr.new'), style: const TextStyle(fontFamily: 'Onest', fontSize: 12, height: 1.25, fontWeight: FontWeight.w700, color: kFairInk)),
            Text(text, style: const TextStyle(fontFamily: 'Unbounded', fontSize: 14.5, height: 1.25, fontWeight: FontWeight.w800, color: kFairInk)),
          ],
        ),
      ),
    );
  }

  bool _pressed = false;

  Widget _knob() {
    final live = widget.canOpen, busy = _playing || widget.busy;
    final word = trKey(live || busy ? 'fr.open' : 'fr.until');
    const shadow = [Shadow(color: Color(0xBF2A0C18), offset: Offset(0, 2))];
    return Positioned(
      left: 121,
      top: 701,
      width: 148,
      height: 152,
      child: Semantics(
        button: true,
        enabled: live && !busy,
        label: '$word ${widget.hint ?? ''}'.trim(),
        excludeSemantics: true,
        child: GestureDetector(
          key: const ValueKey('fair-open'),
          behavior: HitTestBehavior.opaque,
          onTapDown: live && !busy ? (_) => setState(() => _pressed = true) : null,
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: () {
            if (!live || busy || _up) return;
            HapticFeedback.lightImpact();
            widget.onOpen();
          },
          child: Stack(
            children: [
              Positioned.fill(child: _art(!live && !busy ? 'off' : (_pressed ? 'down' : 'knob'))),
              Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _Bulbs(_lamp, run: busy, off: !live && !busy)))),
              Positioned(
                left: 37,
                right: 37,
                top: 40,
                bottom: 47,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: live || busy ? 160 : 74),
                          child: Text(
                            word,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontFamily: 'Unbounded', fontSize: 13.5, height: 1.08, fontWeight: FontWeight.w800, color: _cream, shadows: shadow),
                          ),
                        ),
                        if (live && !busy && widget.hint != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              widget.hint!,
                              style: const TextStyle(fontFamily: 'Onest', fontSize: 10.5, height: 1.2, fontWeight: FontWeight.w800, color: Color(0xFFFFE3A0), shadows: shadow),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shutters() => Positioned(
    left: 17,
    top: 112,
    width: 356,
    height: 579,
    child: IgnorePointer(
      child: AnimatedBuilder(
        animation: _shut,
        builder: (context, _) {
          if (_shut.value == 0) return const SizedBox.shrink();
          return ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: OverflowBox(
              maxWidth: 390,
              maxHeight: 596,
              alignment: Alignment.topCenter,
              child: Transform.translate(offset: Offset(0, -596 * (1 - const Cubic(.4, 0, .2, 1).transform(_shut.value))), child: _art('shut', width: 390, height: 596)),
            ),
          );
        },
      ),
    ),
  );

  List<Widget> _bar() {
    const plate = Color(0xE62A0C18), ink = Color(0xFFFFECCB);
    Widget round(double left, IconData icon, String label, VoidCallback tap, {bool dot = false}) => Positioned(
      left: left,
      top: 34,
      width: 46,
      height: 46,
      child: Material(
        color: plate,
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: label,
          onPressed: tap,
          padding: EdgeInsets.zero,
          icon: Badge(isLabelVisible: dot, smallSize: 9, backgroundColor: const Color(0xFFE8505B), child: Icon(icon, size: 24, color: ink)),
        ),
      ),
    );
    return [
      round(14, Icons.arrow_back_ios_new_rounded, MaterialLocalizations.of(context).backButtonTooltip, widget.onBack),
      if (widget.tabs != null) Positioned(left: 69, top: 34, width: 252, height: 46, child: widget.tabs!),
      round(330, Icons.more_horiz_rounded, trKey('fr.odds'), widget.onMore, dot: widget.moreDot),
    ];
  }

  Widget _rays() => Positioned(
    left: -205,
    top: -60,
    width: 800,
    height: 800,
    child: IgnorePointer(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 400),
        opacity: _won ? 1 : 0,
        child: ValueListenableBuilder(
          valueListenable: _time,
          child: const RepaintBoundary(child: CustomPaint(size: Size.square(800), painter: FairRays())),
          builder: (context, t, child) => _won ? Transform.rotate(angle: t / 40 * 2 * math.pi, child: child) : const SizedBox.shrink(),
        ),
      ),
    ),
  );

  Widget _prize() => Positioned(
    left: 95,
    top: 240,
    width: 200,
    height: 200,
    child: IgnorePointer(
      child: AnimatedOpacity(
        duration: Duration(milliseconds: _up ? 90 : 220),
        opacity: _up ? 1 : 0,
        child: AnimatedBuilder(
          animation: _fly,
          child: Center(child: _big),
          builder: (context, child) {
            final t = _fly.value;
            const rise = Offset(0, -18);
            final a = _ease.transform((t / .72).clamp(0, 1)), b = _ease.transform(((t - .72) / .28).clamp(0, 1));
            final at = Offset.lerp(Offset.lerp(_from, rise, a), Offset.zero, b)!;
            final k = _scale + (1.12 - _scale) * a - .12 * b;
            return Transform.translate(offset: at, child: Transform.scale(scale: k, child: child));
          },
        ),
      ),
    ),
  );

  Widget _paper() {
    final (kind, title, note) = _text;
    final two = _won && widget.extra != null;
    Widget key(String art, String text, VoidCallback tap, {Key? id}) => Expanded(
      child: _PaperButton(key: id, art: art, text: text, onTap: tap),
    );
    return Positioned(
      left: 13,
      top: 500,
      width: 364,
      height: 258,
      child: IgnorePointer(
        ignoring: !_card,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 280),
          opacity: _card ? 1 : 0,
          child: AnimatedSlide(
            duration: Duration(milliseconds: _still ? 0 : 420),
            curve: const Cubic(.2, 0, 0, 1),
            offset: _card ? Offset.zero : const Offset(0, .23),
            child: Stack(
              children: [
                _art('paper', width: 364, height: 184),
                Positioned(
                  left: 28,
                  right: 28,
                  top: 24,
                  height: 136,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: 308,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(kind, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Onest', fontSize: 14, height: 1.3, fontWeight: FontWeight.w800, color: Color(0xFF8D2632))),
                          const SizedBox(height: 5),
                          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Unbounded', fontSize: 21, height: 1.15, fontWeight: FontWeight.w800, color: kFairInk)),
                          const SizedBox(height: 6),
                          Text(note, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Onest', fontSize: 15, height: 1.3, fontWeight: FontWeight.w700, color: Color(0xFF5B3226))),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 7,
                  top: 186,
                  width: 350,
                  height: 66,
                  child: Row(
                    children: [
                      if (two) key('b3', widget.extra!, _extra, id: const ValueKey('fair-extra')),
                      key(two ? 'b2' : 'b1', trKey(_won ? 'fr.take' : 'fr.back'), _close, id: const ValueKey('fair-take')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Нарисованная кнопка под карточкой.
class _PaperButton extends StatefulWidget {
  const _PaperButton({super.key, required this.art, required this.text, required this.onTap});

  final String art, text;
  final VoidCallback onTap;

  @override
  State<_PaperButton> createState() => _PaperButtonState();
}

class _PaperButtonState extends State<_PaperButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.text,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 90),
        scale: _down ? .97 : 1,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _art(widget.art),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(widget.text, maxLines: 1, style: const TextStyle(fontFamily: 'Unbounded', fontSize: 16, fontWeight: FontWeight.w800, color: _cream)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Двенадцать лампочек вокруг кнопки: в покое мигают через одну, во время
/// розыгрыша огонь бежит по кругу.
class _Bulbs extends CustomPainter {
  _Bulbs(this.phase, {required this.run, required this.off}) : super(repaint: phase);

  final ValueNotifier<double> phase;
  final bool run, off;

  @override
  void paint(Canvas canvas, Size size) {
    if (off) return;
    final p = Paint();
    for (var i = 0; i < 12; i++) {
      final q = (phase.value - i) % 12;
      final o = run ? (q < 4 ? 1 - q / 4 : 0.0) : (i.isOdd == phase.value.floor().isOdd ? 1.0 : .12);
      if (o <= 0) continue;
      final t = i * math.pi / 6 - math.pi / 2, c = Offset(74 + 55 * math.cos(t), 74 + 55 * math.sin(t));
      void dot(double r, Color color, [double a = 1, Offset d = Offset.zero]) =>
          canvas.drawCircle(c + d, r, p..color = color.withValues(alpha: a * o));
      dot(13, const Color(0xFFFFDF7A), .2);
      dot(9.4, const Color(0xFFFFDF7A), .3);
      dot(6.6, kFairInk);
      dot(5.2, const Color(0xFFFFD35E));
      dot(2.6, const Color(0xFFFFFBE6), 1, const Offset(-1.2, -1.4));
    }
  }

  @override
  bool shouldRepaint(_Bulbs old) => old.run != run || old.off != off;
}
