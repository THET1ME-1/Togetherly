import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../dict_strings.dart';
import '../../models/giant_tree.dart';

/// Конверт победителя «Одной ёлки на всех» — перенос `letter()` сайта игр
/// (togetherly-games/site/assets/tree/tree-draw.js) один в один: те же формы
/// и цвета конверта, печать «ПОБЕДИТЕЛЬ · ЁЛКА 2026», те же шаги и тайминги.
///
/// Печать трескается на две половинки с сургучными крошками, клапан
/// откидывается назад и показывает изнанку, конверт вздрагивает, сложенное
/// письмо выезжает из кармана, конверт уходит вниз, письмо разворачивается по
/// сгибу, из-за него выходит билет Плюса. Само открывается через 6 с.
///
/// Возвращает true, если нажата кнопка «Выбрать эмоции».
Future<bool> showGiantLetter(BuildContext context, {required GiantTreeMe me}) async {
  final picked = await Navigator.of(context).push<bool>(PageRouteBuilder<bool>(
    opaque: false,
    barrierDismissible: false,
    settings: const RouteSettings(name: '/giant_letter'),
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, _, _) => GiantLetterScreen(me: me),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOut), child: child),
  ));
  return picked ?? false;
}

// Цвета конверта и письма — как на сайте.
const Color _ink = Color(0xFF2B1D26);
const Color _pink = Color(0xFFFF6FAE);
const Color _paper = Color(0xFFFFF6EF);
const Color _paperBack = Color(0xFFF6E7DC);

// Шаги после касания печати, мс (letter() на сайте).
const int _flapAt = 350, _flapMs = 900, _flapBehindAt = 830;
const int _riseAt = 1300, _riseMs = 1300;
const int _handAt = 2800, _handMs = 900, _fallMs = 1000;
const int _unfoldAt = 3800, _unfoldMs = 1000;
const int _ticketAt = 4700, _ticketMs = 900, _burstAt = 5350, _confettiMs = 3500;
const int _totalMs = 9000;
const Duration _autoOpen = Duration(seconds: 6);

class GiantLetterScreen extends StatefulWidget {
  const GiantLetterScreen({super.key, required this.me});

  final GiantTreeMe me;

  @override
  State<GiantLetterScreen> createState() => _GiantLetterScreenState();
}

class _GiantLetterScreenState extends State<GiantLetterScreen> with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  late final AnimationController _open = AnimationController(vsync: this, duration: const Duration(milliseconds: _totalMs));
  late final Ticker _physics = createTicker(_step);
  final List<_Part> _parts = [];
  final math.Random _rnd = math.Random();
  Duration _last = Duration.zero;
  bool _opened = false, _burst = false;
  Timer? _auto;
  bool _calm = false;
  Size _size = Size.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final calm = MediaQuery.of(context).disableAnimations;
    if (calm == _calm && (_intro.isAnimating || _intro.isCompleted || _opened)) return;
    _calm = calm;
    if (_calm) {
      // Без анимаций — сразу развёрнутое письмо.
      _intro.value = 1;
      _opened = true;
      _open.value = 1;
      return;
    }
    if (!_intro.isAnimating && !_intro.isCompleted) {
      _intro.forward();
      _pulse.repeat();
      _auto = Timer(_autoOpen, _openSeal);
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    _physics.dispose();
    _intro.dispose();
    _pulse.dispose();
    _open.dispose();
    super.dispose();
  }

  double get _ms => _open.value * _totalMs;

  void _openSeal() {
    if (_opened || !mounted) return;
    _auto?.cancel();
    HapticFeedback.mediumImpact();
    setState(() => _opened = true);
    _pulse.stop();
    // Сургучные крошки из-под печати.
    final g = _geometry(_size);
    final c = g.sealCenter;
    for (var i = 0; i < 16; i++) {
      final a = math.pi * (0.15 + _rnd.nextDouble() * 0.7);
      final v = 80 + _rnd.nextDouble() * 180;
      _parts.add(_Part(_PartKind.flake, c, Offset(math.cos(a) * v * (_rnd.nextBool() ? -1 : 1), math.sin(a) * v * 0.6),
          drag: 1.5, grav: 1, max: 1, size: 1.6 + _rnd.nextDouble() * 2.4, color: i.isOdd ? const Color(0xFFE2336E) : const Color(0xFFB51F55)));
    }
    _open.forward(from: 0);
    _last = Duration.zero;
    if (!_physics.isActive) _physics.start();
  }

  void _step(Duration now) {
    final dt = _last == Duration.zero ? 0.016 : (now - _last).inMicroseconds / 1e6;
    _last = now;
    final ms = _ms;
    if (!_burst && ms >= _burstAt) {
      _burst = true;
      HapticFeedback.lightImpact();
      final g = _geometry(_size);
      final c = g.ticketCenter;
      for (var i = 0; i < 26; i++) {
        final a = -math.pi * (0.1 + _rnd.nextDouble() * 0.8);
        final v = 140 + _rnd.nextDouble() * 240;
        final spark = i % 3 != 0;
        _parts.add(_Part(spark ? _PartKind.spark : _PartKind.heart, c, Offset(math.cos(a) * v, math.sin(a) * v),
            drag: 2.4, grav: 0.4, max: 0.9 + _rnd.nextDouble() * 0.5, size: spark ? 2.2 : 9,
            rot: _rnd.nextDouble() * 6, spin: (_rnd.nextDouble() - 0.5) * 6, color: spark ? const Color(0xFFFFD27A) : _pink));
      }
    }
    // Мягкий дождь из сердечек после билета.
    if (_burst && ms < _burstAt + _confettiMs && _rnd.nextDouble() < 0.45) {
      final heart = _rnd.nextDouble() < 0.7;
      const colors = [Color(0xFFFFD27A), Color(0xFFFFFFFF), Color(0xFFFFB3CD)];
      _parts.add(_Part(heart ? _PartKind.heart : _PartKind.flake, Offset(_rnd.nextDouble() * _size.width, -20),
          Offset((_rnd.nextDouble() - 0.5) * 40, 60 + _rnd.nextDouble() * 70),
          drag: 0.2, grav: 0.02, max: 6, size: 6 + _rnd.nextDouble() * 8, rot: _rnd.nextDouble() * 6, spin: (_rnd.nextDouble() - 0.5) * 2,
          color: _rnd.nextDouble() < 0.6 ? _pink : colors[_rnd.nextInt(3)]));
    }
    for (final p in _parts) {
      p.step(dt);
    }
    _parts.removeWhere((p) => p.life >= p.max || p.pos.dy > _size.height + 40);
    if (_parts.isEmpty && ms >= _burstAt + _confettiMs) _physics.stop();
    setState(() {});
  }

  void _finish(bool pick) {
    HapticFeedback.selectionClick();
    Navigator.of(context).pop(pick);
  }

  String get _title => trKey('gt.$_tier.title');

  String get _tier => switch (widget.me.tier) { 'forever' || 'month' || 'week' => widget.me.tier, _ => 'week' };

  String get _text {
    final names = widget.me.names.trim();
    return names.isEmpty ? trKey('gt.$_tier.text') : trKey('gt.$_tier.textNames').replaceAll('{names}', names);
  }

  bool get _canPick => widget.me.canPick(DateTime.now());

  _Geo _geometry(Size s) {
    final envW = math.min(s.width * 0.86, 400.0);
    final envH = envW * 210 / 300;
    final fw = math.min(s.width * 0.88, 380.0);
    final half = _LetterMetrics.halfHeight(
        fw: fw, screenW: s.width, title: _title, text: _text, button: _button, scaler: MediaQuery.textScalerOf(context));
    return _Geo(s, envW, envH, fw, half);
  }

  String get _button => _canPick ? trKey('gt.pickEmotions') : trKey('gt.done');

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: LayoutBuilder(builder: (context, box) {
          _size = box.biggest;
          final g = _geometry(_size);
          return AnimatedBuilder(
            animation: Listenable.merge([_intro, _pulse, _open]),
            builder: (context, _) => Stack(
              clipBehavior: Clip.none,
              children: [
                const Positioned.fill(child: _Backdrop()),
                ..._scene(g),
                Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _PartsPainter(_parts)))),
              ],
            ),
          );
        }),
      ),
    );
  }

  List<Widget> _scene(_Geo g) {
    final ms = _calm ? _totalMs.toDouble() : _ms;
    final env = _envPose(g, ms);
    final inHand = ms >= _handAt;
    final letter = _Letter(
      width: g.fw,
      half: g.half,
      title: _title,
      text: _text,
      button: _button,
      fold: _unfold(ms),
      ticket: _ticket(ms),
      buttonActive: ms >= _unfoldAt + _unfoldMs * 0.8,
      onButton: () => _finish(_canPick),
    );
    final flapBehind = ms >= _flapBehindAt;
    final flapAngle = _flap(ms);

    Widget envelope({required bool withLetter}) {
      final rise = _riseOf(g, ms);
      return Positioned(
        left: g.size.width / 2 - g.envW / 2,
        top: g.size.height / 2 + env.dy,
        width: g.envW,
        height: g.envH,
        child: Opacity(
          opacity: env.opacity,
          child: Transform.rotate(
            angle: env.rot * math.pi / 180,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (flapBehind) _FlapView(angle: flapAngle),
                Positioned.fill(child: CustomPaint(painter: _BackPainter())),
                if (withLetter)
                  // Карман: письмо видно только выше нижних 4% и между 8% по бокам.
                  Positioned(
                    left: g.envW * 0.08,
                    right: g.envW * 0.08,
                    top: -g.envH * 4.2,
                    bottom: g.envH * 0.04,
                    child: ClipRect(
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: 0,
                            top: g.envH * 4.2 + g.envH * 0.14 + rise,
                            child: Transform.scale(
                              scale: g.k,
                              alignment: Alignment.topLeft,
                              child: SizedBox(width: g.fw, child: IgnorePointer(child: letter)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Positioned.fill(child: CustomPaint(painter: _FrontPainter())),
                if (!flapBehind) _FlapView(angle: flapAngle),
                _sealView(g, ms),
                if (!_opened)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: g.envH + 14,
                    child: Text(trKey('gt.tapSeal'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontFamily: 'Onest', fontSize: 15, fontWeight: FontWeight.w500, color: Color(0xD9FFFFFF))),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    if (!inHand) return [envelope(withLetter: true)];

    // Письмо в руках: из своего места в конверте встаёт в середину.
    final p = _ease(const Cubic(.22, 1, .36, 1), (ms - _handAt) / _handMs);
    final from = g.letterInEnvelope(_riseOf(g, _handAt.toDouble()));
    final to = g.letterInHand;
    final left = _lerp(from.dx, to.dx, p), top = _lerp(from.dy, to.dy, p), scale = _lerp(g.k, g.handScale, p);
    return [
      envelope(withLetter: false),
      Positioned(
        left: left,
        top: top,
        child: Transform.scale(scale: scale, alignment: Alignment.topLeft, child: SizedBox(width: g.fw, child: letter)),
      ),
    ];
  }

  Widget _sealView(_Geo g, double ms) {
    final side = g.envW * 0.28;
    final broken = _opened;
    final t = broken ? _ease(const Cubic(.5, 0, .75, .4), ms / 900) : 0.0;
    final pulse = broken ? 1.0 : 1 + 0.06 * (0.5 - 0.5 * math.cos(_pulse.value * 2 * math.pi));
    Widget half(int i) {
      final dir = i == 0 ? -1.0 : 1.0;
      return Opacity(
        opacity: (1 - t).clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(dir * 0.30 * side * t, 1.5 * side * t),
          child: Transform.rotate(
            angle: (i == 0 ? -40 : 36) * t * math.pi / 180,
            child: CustomPaint(size: Size.square(side), painter: _SealPainter(half: i, text: trKey('gt.seal'))),
          ),
        ),
      );
    }

    return Positioned(
      left: g.envW / 2 - side / 2,
      top: g.envH * 0.55 - side / 2,
      width: side,
      height: side,
      child: Semantics(
        button: true,
        label: trKey('gt.openLetter'),
        child: GestureDetector(
          key: const Key('giant-seal'),
          behavior: HitTestBehavior.opaque,
          onTap: broken ? null : _openSeal,
          child: Transform.scale(scale: pulse, child: Stack(children: [half(0), half(1)])),
        ),
      ),
    );
  }

  // ── позы по времени ───────────────────────────────────────────────────────

  ({double dy, double rot, double opacity}) _envPose(_Geo g, double ms) {
    if (!_opened) {
      final p = _ease(const Cubic(.22, 1, .36, 1), _intro.value);
      return (dy: _lerp(0.70 * g.size.height, -0.32 * g.envH, p), rot: _lerp(8, -1.5, p), opacity: 1);
    }
    if (ms < _riseAt) {
      // Вздрагивает, когда отходит клапан.
      final t = ((ms - _flapAt) / 700).clamp(0.0, 1.0);
      final keys = [(0.0, -0.32, -1.5), (0.35, -0.31, 0.8), (0.7, -0.32, -0.6), (1.0, -0.32, 0.0)];
      final k = _keyframes(keys, _ease(Curves.easeInOut, t));
      return (dy: k.$1 * g.envH, rot: k.$2, opacity: 1);
    }
    if (ms < _handAt) {
      final p = _ease(const Cubic(.4, 0, .2, 1), (ms - _riseAt) / _riseMs);
      return (dy: _lerp(-0.32, -0.14, p) * g.envH, rot: 0, opacity: 1);
    }
    final t = ((ms - _handAt) / _fallMs).clamp(0.0, 1.0);
    final start = -0.14 * g.envH;
    if (t < 0.6) {
      final p = _ease(const Cubic(.55, 0, .75, .3), t / 0.6);
      return (dy: _lerp(start, 0.40 * g.size.height, p), rot: _lerp(0, 4, p), opacity: 1);
    }
    final p = _ease(const Cubic(.55, 0, .75, .3), (t - 0.6) / 0.4);
    return (dy: _lerp(0.40 * g.size.height, 1.10 * g.size.height, p), rot: _lerp(4, 6, p), opacity: 1 - p);
  }

  double _riseOf(_Geo g, double ms) {
    if (ms < _riseAt) return 0;
    final p = _ease(const Cubic(.4, 0, .2, 1), (ms - _riseAt) / _riseMs);
    return -g.half * g.k * 0.8 * p;
  }

  double _flap(double ms) {
    if (!_opened) return 0;
    final t = ((ms - _flapAt) / _flapMs).clamp(0.0, 1.0);
    final e = _ease(const Cubic(.45, 0, .25, 1), t);
    return e < 0.55 ? _lerp(0, -100, e / 0.55) : _lerp(-100, -180, (e - 0.55) / 0.45);
  }

  double _unfold(double ms) {
    if (ms < _unfoldAt) return 178;
    return _lerp(178, 0, _ease(const Cubic(.45, 0, .2, 1), (ms - _unfoldAt) / _unfoldMs));
  }

  /// Билет Плюса: (сдвиг в долях своей высоты, масштаб, поворот в градусах, прозрачность).
  ({double ty, double scale, double rot, double opacity}) _ticket(double ms) {
    if (ms < _ticketAt) return (ty: 0.8, scale: 0.7, rot: 0, opacity: 0);
    final t = _ease(const Cubic(.22, 1, .36, 1), (ms - _ticketAt) / _ticketMs);
    final keys = [(0.0, 0.8, 0.7, 0.0, 0.0), (0.25, 0.3, 0.8, -2.0, 1.0), (0.75, -0.06, 1.04, -7.0, 1.0), (1.0, 0.0, 1.0, -6.0, 1.0)];
    for (var i = 0; i < keys.length - 1; i++) {
      final a = keys[i], b = keys[i + 1];
      if (t <= b.$1) {
        final f = (t - a.$1) / (b.$1 - a.$1);
        return (ty: _lerp(a.$2, b.$2, f), scale: _lerp(a.$3, b.$3, f), rot: _lerp(a.$4, b.$4, f), opacity: _lerp(a.$5, b.$5, f));
      }
    }
    return (ty: 0, scale: 1, rot: -6, opacity: 1);
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;
double _ease(Curve c, double t) => c.transform(t.clamp(0.0, 1.0));

(double, double) _keyframes(List<(double, double, double)> keys, double t) {
  for (var i = 0; i < keys.length - 1; i++) {
    final a = keys[i], b = keys[i + 1];
    if (t <= b.$1) {
      final f = (t - a.$1) / (b.$1 - a.$1);
      return (_lerp(a.$2, b.$2, f), _lerp(a.$3, b.$3, f));
    }
  }
  return (keys.last.$2, keys.last.$3);
}

/// Размеры сцены: конверт, письмо, где письмо в кармане и в руках.
class _Geo {
  _Geo(this.size, this.envW, this.envH, this.fw, this.half);
  final Size size;
  final double envW, envH, fw, half;

  /// Масштаб письма в кармане: шириной во внутренность конверта.
  double get k => envW * 0.84 / fw;

  double get envBaseTop => size.height / 2 - 0.32 * envH;

  Offset get sealCenter => Offset(size.width / 2, envBaseTop + envH * 0.55);

  /// Левый верх письма в кармане при конверте на -14% (момент «в руки»).
  Offset letterInEnvelope(double rise) =>
      Offset(size.width / 2 - envW / 2 + envW * 0.08, size.height / 2 - 0.14 * envH + envH * 0.14 + rise);

  /// Масштаб письма в руках: 1, а если письмо выше экрана (узкий телефон и
  /// самый крупный шрифт) — ужато, чтобы кнопка не ушла за край.
  double get handScale {
    final room = size.height - fw * 0.26 - 24;
    return math.min(1.0, room / (half * 2));
  }

  /// Письмо в руках: по центру, верх не выше четверти ширины письма.
  Offset get letterInHand {
    final fh = half * 2 * handScale;
    final ty = math.max(fw * 0.26, (size.height - fh) / 2 + fw * 0.06);
    return Offset((size.width - fw * handScale) / 2, ty);
  }

  Offset get ticketCenter {
    final tw = fw * 0.44 * handScale;
    final top = letterInHand.dy + 34 * handScale - tw;
    return Offset(size.width / 2, top + tw / 2);
  }
}

/// Высота половины письма: обе половины по сгибу равной высоты, как у
/// настоящего — по большей из двух.
class _LetterMetrics {
  static const double border = 3;

  static TextStyle labelStyle() => const TextStyle(fontFamily: 'Onest', fontSize: 12, height: 1.3, fontWeight: FontWeight.w600, letterSpacing: 12 * 0.14, wordSpacing: 0, color: Color(0xFFD6336C));

  static TextStyle titleStyle(double screenW) => TextStyle(
      fontFamily: 'Unbounded', fontSize: (screenW * 0.056).clamp(22.0, 30.0), height: 1.08, fontWeight: FontWeight.w700, letterSpacing: -0.4, wordSpacing: 0, color: _ink);

  // Интервалы заданы явно: иначе Text под Material наследует letterSpacing
  // темы (0,25), а расчёт высоты его не знает — абзац выходил на строку длиннее.
  static const TextStyle textStyle = TextStyle(fontFamily: 'Onest', fontSize: 15, height: 1.4, fontWeight: FontWeight.w500, letterSpacing: 0, wordSpacing: 0, color: Color(0xFF5B4651));

  static const TextStyle buttonStyle = TextStyle(fontFamily: 'Onest', fontSize: 16, height: 1.25, fontWeight: FontWeight.w700, letterSpacing: 0, wordSpacing: 0, color: _ink);

  static double _h(String s, TextStyle st, double w, TextScaler scaler) {
    final tp = TextPainter(text: TextSpan(text: s, style: st), textDirection: TextDirection.ltr, textAlign: TextAlign.center, textScaler: scaler)
      ..layout(maxWidth: w);
    return tp.height;
  }

  static double halfHeight(
      {required double fw, required double screenW, required String title, required String text, required String button, required TextScaler scaler}) {
    final inner = fw - 2 * 18 - 2 * border;
    final top = border + 24 + _h(trKey('gt.letterFrom').toUpperCase(), labelStyle(), inner, scaler) + 6 + _h(title, titleStyle(screenW), inner, scaler) + 14 + border;
    // Кнопка 48 и выше, если крупный шрифт телефона раздувает подпись.
    final btn = math.max(48.0, _h(button, buttonStyle, inner - 48, scaler) + 20);
    final face = 14 + _h(text, textStyle, inner, scaler) + 14 + btn + 18 + 2;
    return math.max(top, face);
  }
}

/// Письмо: верхняя половина с заголовком, нижняя загнута назад по сгибу на
/// [fold] градусов (178 — сложено, 0 — развёрнуто), из-за письма выходит
/// билет Плюса.
class _Letter extends StatelessWidget {
  const _Letter({
    required this.width,
    required this.half,
    required this.title,
    required this.text,
    required this.button,
    required this.fold,
    required this.ticket,
    required this.buttonActive,
    required this.onButton,
  });

  final double width, half, fold;
  final String title, text, button;
  final ({double ty, double scale, double rot, double opacity}) ticket;
  final bool buttonActive;
  final VoidCallback onButton;

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final tw = width * 0.44;
    final faceUp = fold < 90;
    final low = Transform(
      alignment: Alignment.topCenter,
      transform: Matrix4.identity()
        ..setEntry(3, 2, 1 / 900)
        ..rotateX(fold * math.pi / 180),
      child: faceUp
          ? _LowFace(height: half, text: text, button: button, active: buttonActive, onButton: onButton)
          : Container(
              height: half,
              decoration: const BoxDecoration(
                color: _paperBack,
                border: Border(left: BorderSide(color: _ink, width: 3), right: BorderSide(color: _ink, width: 3), bottom: BorderSide(color: _ink, width: 3)),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(12)),
              ),
            ),
    );
    // Высота на обе половины: иначе кнопка в нижней лежала бы за границей
    // виджета, и касание до неё не доходило.
    return SizedBox(
      width: width,
      height: half * 2,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Билет за письмом: снизу из-за верхней половины.
          Positioned(
            left: (width - tw) / 2,
            top: 34 - tw,
            width: tw,
            height: tw,
            child: Opacity(
              opacity: ticket.opacity.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, ticket.ty * tw),
                child: Transform.rotate(
                  angle: ticket.rot * math.pi / 180,
                  child: Transform.scale(scale: ticket.scale, child: Image.asset('assets/images/gifts/chest_plus.webp', fit: BoxFit.contain)),
                ),
              ),
            ),
          ),
          Positioned(left: 0, right: 0, top: half, height: half, child: low),
          Positioned(left: 0, right: 0, top: 0, height: half, child: _TopHalf(title: title, screenW: screenW)),
        ],
      ),
    );
  }
}

class _TopHalf extends StatelessWidget {
  const _TopHalf({required this.title, required this.screenW});
  final String title;
  final double screenW;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _TopHalfPainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(21, 27, 21, 17),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(trKey('gt.letterFrom').toUpperCase(), textAlign: TextAlign.center, style: _LetterMetrics.labelStyle()),
            const SizedBox(height: 6),
            Text(title, key: const Key('giant-letter-title'), textAlign: TextAlign.center, style: _LetterMetrics.titleStyle(screenW)),
          ],
        ),
      ),
    );
  }
}

class _TopHalfPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const r = Radius.circular(12);
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndCorners(rect, topLeft: r, topRight: r);
    canvas.drawRRect(shape, Paint()..color = _paper);
    final ink = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    // Бока и верх сплошной тушью, низ — пунктиром линии сгиба.
    final path = Path()
      ..moveTo(1.5, size.height)
      ..lineTo(1.5, 13.5)
      ..arcToPoint(const Offset(13.5, 1.5), radius: const Radius.circular(12))
      ..lineTo(size.width - 13.5, 1.5)
      ..arcToPoint(Offset(size.width - 1.5, 13.5), radius: const Radius.circular(12))
      ..lineTo(size.width - 1.5, size.height);
    canvas.drawPath(path, ink);
    final dash = Paint()
      ..color = _ink.withValues(alpha: 0.35)
      ..strokeWidth = 3;
    for (var x = 3.0; x < size.width - 3; x += 12) {
      canvas.drawLine(Offset(x, size.height - 1.5), Offset(math.min(x + 6, size.width - 3), size.height - 1.5), dash);
    }
  }

  @override
  bool shouldRepaint(_TopHalfPainter old) => false;
}

class _LowFace extends StatelessWidget {
  const _LowFace({required this.height, required this.text, required this.button, required this.active, required this.onButton});
  final double height;
  final String text, button;
  final bool active;
  final VoidCallback onButton;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      // Рамка Container сама прибавляется к отступу: 18 + 3 по бокам, 15 + 3 снизу.
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 15),
      decoration: const BoxDecoration(
        color: _paper,
        border: Border(left: BorderSide(color: _ink, width: 3), right: BorderSide(color: _ink, width: 3), bottom: BorderSide(color: _ink, width: 3)),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(12)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(text, key: const Key('giant-letter-text'), textAlign: TextAlign.center, style: _LetterMetrics.textStyle),
          const SizedBox(height: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Material(
              color: _pink,
              shape: const StadiumBorder(side: BorderSide(color: _ink, width: 3)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('giant-letter-button'),
                onTap: active ? onButton : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                  child: Text(button, textAlign: TextAlign.center, style: _LetterMetrics.buttonStyle),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Фон под конвертом: ночь, без свечения.
class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xF21A1430), Color(0xF2341B36)],
          ),
        ),
      );
}

// ── конверт ─────────────────────────────────────────────────────────────────

/// Пути конверта в его системе 300×210, как в SVG сайта.
class _Env {
  static Matrix4 fit(Size s) => Matrix4.diagonal3Values(s.width / 300, s.height / 210, 1);

  static Path rr(double x, double y, double w, double h, double r) => Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)));

  static Path poly(List<double> p) {
    final path = Path()..moveTo(p[0], p[1]);
    for (var i = 2; i < p.length; i += 2) {
      path.lineTo(p[i], p[i + 1]);
    }
    return path..close();
  }

  static final Path flapShape = Path()
    ..moveTo(6, 6)
    ..lineTo(294, 6)
    ..lineTo(162, 118)
    ..quadraticBezierTo(150, 128, 138, 118)
    ..close();

  static Paint fill(Color c) => Paint()..color = c;

  static Paint stroke(Color c, double w, {double opacity = 1}) => Paint()
    ..color = c.withValues(alpha: opacity)
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Штриховка тени тушью (как `pattern#hatch` сайта: шаг 7, наклон −35°).
  static void hatch(Canvas c, Path region) {
    c.save();
    c.clipPath(region);
    final p = Paint()
      ..color = _ink.withValues(alpha: 0.22)
      ..strokeWidth = 1.4;
    const a = -35 * math.pi / 180;
    final dx = math.cos(a + math.pi / 2), dy = math.sin(a + math.pi / 2);
    for (var i = -60; i < 60; i++) {
      final ox = i * 7 * math.cos(a), oy = i * 7 * math.sin(a);
      c.drawLine(Offset(150 + ox - dx * 400, 105 + oy - dy * 400), Offset(150 + ox + dx * 400, 105 + oy + dy * 400), p);
    }
    c.restore();
  }
}

class _BackPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.transform(_Env.fit(size).storage);
    final body = _Env.rr(6, 6, 288, 198, 14);
    canvas.drawPath(body, _Env.fill(const Color(0xFFFF8DB4)));
    canvas.drawPath(body, _Env.stroke(_ink, 4));
    final tri = _Env.poly([6, 6, 150, 126, 294, 6]);
    canvas.drawPath(tri, _Env.fill(const Color(0xFFE96F9E)));
    _Env.hatch(canvas, tri);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BackPainter old) => false;
}

class _FrontPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.transform(_Env.fit(size).storage);
    final pocket = Path()
      ..moveTo(6, 6)
      ..lineTo(150, 126)
      ..lineTo(294, 6)
      ..lineTo(294, 190)
      ..quadraticBezierTo(294, 204, 280, 204)
      ..lineTo(20, 204)
      ..quadraticBezierTo(6, 204, 6, 190)
      ..close();
    canvas.drawPath(pocket, _Env.fill(const Color(0xFFFFB3CD)));
    final shade = Path()
      ..moveTo(172, 112)
      ..lineTo(291, 14)
      ..lineTo(291, 190)
      ..quadraticBezierTo(291, 201, 280, 201)
      ..close();
    _Env.hatch(canvas, shade);
    canvas.drawPath(pocket, _Env.stroke(_ink, 4));
    final seams = _Env.stroke(_ink, 3);
    canvas.drawLine(const Offset(10, 200), const Offset(138, 122), seams);
    canvas.drawLine(const Offset(290, 200), const Offset(162, 122), seams);
    canvas.drawPath(Path()..moveTo(24, 184)..relativeQuadraticBezierTo(5, -7, 12, -10), _Env.stroke(Colors.white, 3, opacity: 0.8));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FrontPainter old) => false;
}

/// Клапан: петля у верхнего края; до 90° видна лицевая сторона, дальше —
/// изнанка (на сайте она повёрнута по Y, поэтому зеркальна по ширине).
class _FlapView extends StatelessWidget {
  const _FlapView({required this.angle});
  final double angle;

  @override
  Widget build(BuildContext context) {
    final back = angle.abs() > 90;
    return Positioned.fill(
      child: Transform(
        alignment: const Alignment(0, -1 + 2 * 0.0286),
        transform: Matrix4.identity()
          ..setEntry(3, 2, 1 / 1100)
          ..rotateX(angle * math.pi / 180),
        child: CustomPaint(painter: _FlapPainter(back: back)),
      ),
    );
  }
}

class _FlapPainter extends CustomPainter {
  _FlapPainter({required this.back});
  final bool back;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.transform(_Env.fit(size).storage);
    if (back) {
      // Изнанка зеркальна по ширине (rotateY(180) на сайте).
      canvas.translate(300, 0);
      canvas.scale(-1, 1);
      canvas.drawPath(_Env.flapShape, _Env.fill(const Color(0xFFFFD3E2)));
      _Env.hatch(canvas, _Env.poly([6, 6, 90, 6, 138, 118]));
      canvas.drawPath(_Env.flapShape, _Env.stroke(_ink, 4));
    } else {
      canvas.drawPath(_Env.flapShape, _Env.fill(const Color(0xFFFF9CC0)));
      _Env.hatch(canvas, _Env.poly([210, 6, 291, 6, 176, 104]));
      canvas.drawPath(_Env.flapShape, _Env.stroke(_ink, 4));
      canvas.drawPath(Path()..moveTo(40, 14)..relativeQuadraticBezierTo(30, 4, 52, 22), _Env.stroke(Colors.white, 3, opacity: 0.7));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlapPainter old) => old.back != back;
}

/// Сургучная печать победителя в системе 100×100: волнистый край, кольцо,
/// надпись по кругу, сердце. [half] 0 — левая половина по линии трещины, 1 — правая.
class _SealPainter extends CustomPainter {
  _SealPainter({required this.half, required this.text});
  final int half;
  final String text;

  static final Path _scallop = () {
    final p = Path();
    for (var i = 0; i <= 56; i++) {
      final a = i / 56 * math.pi * 2;
      final r = 44 + 3.2 * math.cos(a * 14) + (i % 3 != 0 ? 0.6 : -0.5);
      final pt = Offset(50 + r * math.cos(a), 50 + r * math.sin(a));
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }();

  static const List<double> _crack = [53, 0, 47, 20, 56, 38, 45, 56, 54, 76, 48, 100];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final clip = Path();
    if (half == 0) {
      clip.moveTo(0, 0);
      for (var i = 0; i < _crack.length; i += 2) {
        clip.lineTo(_crack[i], _crack[i + 1]);
      }
      clip.lineTo(0, 100);
    } else {
      clip.moveTo(100, 0);
      for (var i = 0; i < _crack.length; i += 2) {
        clip.lineTo(_crack[i], _crack[i + 1]);
      }
      clip.lineTo(100, 100);
    }
    canvas.clipPath(clip..close());
    canvas.drawPath(_scallop, Paint()..color = const Color(0xFFE2336E));
    canvas.drawPath(_scallop, _Env.stroke(_ink, 3));
    canvas.save();
    canvas.translate(50, 50);
    canvas.scale(0.9);
    canvas.translate(-50, -50);
    canvas.drawPath(_scallop, _Env.stroke(const Color(0xFFF15A8E), 2));
    canvas.restore();
    canvas.drawCircle(const Offset(50, 50), 23, Paint()..color = const Color(0xFFEF4F86));
    canvas.drawCircle(const Offset(50, 50), 23, _Env.stroke(const Color(0xFFB51F55), 2.5));
    _ringText(canvas);
    final heart = Path()
      ..moveTo(50, 61)
      ..cubicTo(33, 49, 39, 36, 50, 44)
      ..cubicTo(61, 36, 67, 49, 50, 61)
      ..close();
    canvas.drawPath(heart, Paint()..color = const Color(0xFFFFD1E2));
    canvas.drawPath(heart, _Env.stroke(_ink, 2.4));
    canvas.drawPath(Path()..moveTo(43, 44)..relativeQuadraticBezierTo(2, -3, 5, -2), _Env.stroke(Colors.white, 1.8));
    canvas.restore();
  }

  /// Надпись по кольцу радиуса 29: с левой точки по часовой через верх, как
  /// `textPath` сайта.
  void _ringText(Canvas canvas) {
    const r = 29.0;
    const style = TextStyle(fontFamily: 'Unbounded', fontSize: 7.4, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: Color(0xFFFFD1E2));
    var angle = math.pi; // левая точка
    for (final ch in text.characters) {
      final tp = TextPainter(text: TextSpan(text: ch, style: style), textDirection: TextDirection.ltr)..layout();
      final w = tp.width;
      final mid = angle + (w / 2) / r;
      canvas.save();
      canvas.translate(50 + r * math.cos(mid), 50 + r * math.sin(mid));
      canvas.rotate(mid + math.pi / 2);
      // базовая линия текста лежит на кольце, буквы наружу
      tp.paint(canvas, Offset(-w / 2, -tp.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
      canvas.restore();
      angle += w / r;
      if (angle > math.pi * 3) break;
    }
  }

  @override
  bool shouldRepaint(_SealPainter old) => old.half != half || old.text != text;
}

// ── искры, крошки, сердечки ─────────────────────────────────────────────────

enum _PartKind { flake, spark, heart }

class _Part {
  _Part(this.kind, this.pos, this.vel, {required this.drag, required this.grav, required this.max, required this.size, this.rot = 0, this.spin = 0, required this.color});
  final _PartKind kind;
  Offset pos, vel;
  final double drag, grav, max, size, spin;
  double rot, life = 0;
  final Color color;

  void step(double dt) {
    life += dt;
    final f = math.exp(-dt * drag);
    vel = Offset(vel.dx * f, vel.dy * f + 520 * grav * dt);
    pos += vel * dt;
    rot += spin * dt;
  }

  double get alpha => life < 0.12 ? life / 0.12 : math.max(0, 1 - math.pow(life / max, 2).toDouble());
}

class _PartsPainter extends CustomPainter {
  _PartsPainter(this.parts);
  final List<_Part> parts;

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in parts) {
      final a = p.alpha.clamp(0.0, 1.0);
      if (a <= 0) continue;
      switch (p.kind) {
        case _PartKind.flake:
          canvas.drawCircle(p.pos, p.size, Paint()..color = p.color.withValues(alpha: a));
        case _PartKind.spark:
          canvas.drawLine(
              p.pos,
              p.pos - p.vel * 0.035,
              Paint()
                ..color = p.color.withValues(alpha: a)
                ..strokeWidth = p.size
                ..strokeCap = StrokeCap.round);
        case _PartKind.heart:
          canvas.save();
          canvas.translate(p.pos.dx, p.pos.dy);
          canvas.rotate(p.rot);
          canvas.scale(p.size / 10);
          final h = Path()
            ..moveTo(0, 3)
            ..cubicTo(-10, -4, -5, -11, 0, -5)
            ..cubicTo(5, -11, 10, -4, 0, 3)
            ..close();
          canvas.drawPath(h, Paint()..color = p.color.withValues(alpha: a));
          canvas.drawPath(
              h,
              Paint()
                ..color = _ink.withValues(alpha: a)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.6);
          canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_PartsPainter old) => true;
}
