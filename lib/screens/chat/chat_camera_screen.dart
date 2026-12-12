import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../services/locale_service.dart';
import '../../theme/profile_theme.dart';
import '../../widgets/chat/chat_haptics.dart';

/// Что сняли: файл и видео ли это.
class ChatShot {
  const ChatShot(this.file, {required this.video});
  final XFile file;
  final bool video;
}

/// Камера чата одной кнопкой: касание — фото, удержание — видео. Пока палец
/// держит запись, движение вверх приближает; щипок по кадру — тоже. Касание
/// кадра наводит резкость в точку.
Future<ChatShot?> openChatCamera(BuildContext context, {required Duration maxVideo}) {
  return Navigator.of(context).push<ChatShot>(PageRouteBuilder(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => ChatCameraScreen(maxVideo: maxVideo),
    transitionsBuilder: (_, anim, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
      child: child,
    ),
  ));
}

class ChatCameraScreen extends StatefulWidget {
  const ChatCameraScreen({super.key, required this.maxVideo});

  final Duration maxVideo;

  @override
  State<ChatCameraScreen> createState() => _ChatCameraScreenState();
}

class _ChatCameraScreenState extends State<ChatCameraScreen> with TickerProviderStateMixin {
  // Последняя выбранная линза живёт до перезапуска: открыл фронтальную —
  // в следующий раз она же.
  static CameraLensDirection _lastLens = CameraLensDirection.back;

  CameraController? _cam;
  List<CameraDescription> _cameras = const [];
  bool _failed = false;
  bool _busy = false;
  bool _recording = false;

  /// Палец ушёл раньше, чем камера подняла запись.
  bool _stopRequested = false;
  FlashMode _flash = FlashMode.off;

  double _minZoom = 1, _maxZoom = 1, _zoom = 1;
  double _zoomAtStart = 1;
  double _holdStartY = 0;

  Offset? _focusAt;
  bool _hint = true;
  Timer? _hintTimer;

  /// Кольцо записи: полный круг — предел длины видео.
  late final AnimationController _ring = AnimationController(vsync: this, duration: widget.maxVideo);

  /// Белая вспышка снимка.
  late final AnimationController _shutter =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 220));

  /// Кольцо наведения резкости.
  late final AnimationController _focus =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  /// Кнопка поддаётся под пальцем.
  late final AnimationController _press =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 140));

  @override
  void initState() {
    super.initState();
    _ring.addStatusListener((s) {
      if (s == AnimationStatus.completed && _recording) _stopVideo();
    });
    _hintTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _hint = false);
    });
    _start();
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _ring.dispose();
    _shutter.dispose();
    _focus.dispose();
    _press.dispose();
    _cam?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        if (mounted) setState(() => _failed = true);
        return;
      }
      var i = _cameras.indexWhere((c) => c.lensDirection == _lastLens);
      if (i < 0) i = 0;
      await _open(_cameras[i]);
    } catch (e) {
      debugPrint('ChatCamera: камера не поднялась — $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _open(CameraDescription d) async {
    final old = _cam;
    if (mounted) setState(() => _cam = null);
    await old?.dispose();
    // 1080p: видео дальше всё равно сжимается под выбранное качество, а 4K
    // на десяти минутах — гигабайты на телефоне.
    final c = CameraController(d, ResolutionPreset.veryHigh, enableAudio: true);
    await c.initialize();
    if (!mounted) {
      await c.dispose();
      return;
    }
    _minZoom = await c.getMinZoomLevel();
    _maxZoom = math.min(await c.getMaxZoomLevel(), 10);
    _zoom = _minZoom;
    try {
      await c.setFlashMode(_flash);
    } catch (_) {
      _flash = FlashMode.off;
    }
    _lastLens = d.lensDirection;
    setState(() => _cam = c);
  }

  Future<void> _flip() async {
    if (_cameras.length < 2 || _recording || _busy) return;
    ChatHaptics.tap();
    final cur = _cam?.description.lensDirection;
    final next = _cameras.firstWhere((c) => c.lensDirection != cur, orElse: () => _cameras.first);
    try {
      await _open(next);
    } catch (e) {
      debugPrint('ChatCamera: смена линзы — $e');
    }
  }

  Future<void> _toggleFlash() async {
    final c = _cam;
    if (c == null) return;
    ChatHaptics.tap();
    final next = switch (_flash) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      _ => FlashMode.off,
    };
    try {
      await c.setFlashMode(next);
      if (mounted) setState(() => _flash = next);
    } catch (e) {
      debugPrint('ChatCamera: вспышка — $e');
    }
  }

  Future<void> _setZoom(double z) async {
    final c = _cam;
    if (c == null) return;
    final v = z.clamp(_minZoom, _maxZoom).toDouble();
    if ((v - _zoom).abs() < 0.01) return;
    _zoom = v;
    try {
      await c.setZoomLevel(v);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _focusTo(Offset local, Size size) async {
    final c = _cam;
    if (c == null || _recording) return;
    final p = Offset((local.dx / size.width).clamp(0, 1), (local.dy / size.height).clamp(0, 1));
    ChatHaptics.step();
    setState(() => _focusAt = local);
    _focus.forward(from: 0);
    try {
      await c.setFocusPoint(p);
      await c.setExposurePoint(p);
    } catch (_) {}
  }

  Future<void> _takePhoto() async {
    final c = _cam;
    if (c == null || !c.value.isInitialized || _busy || _recording) return;
    _busy = true;
    ChatHaptics.morph();
    if (!MediaQuery.disableAnimationsOf(context)) _shutter.forward(from: 0);
    try {
      final f = await c.takePicture();
      if (!mounted) return;
      ChatHaptics.drop();
      Navigator.of(context).pop(ChatShot(f, video: false));
    } catch (e) {
      debugPrint('ChatCamera: снимок не вышел — $e');
      ChatHaptics.error();
      _busy = false;
    }
  }

  Future<void> _startVideo(double y) async {
    final c = _cam;
    if (c == null || !c.value.isInitialized || _busy || _recording) return;
    _busy = true;
    _stopRequested = false;
    _holdStartY = y;
    _zoomAtStart = _zoom;
    ChatHaptics.recordStart();
    try {
      await c.startVideoRecording();
      if (!mounted) return;
      setState(() {
        _recording = true;
        _hint = false;
      });
      _ring.forward(from: 0);
      // Запись поднимается не сразу: палец мог уйти раньше.
      if (_stopRequested) await _stopVideo();
    } catch (e) {
      debugPrint('ChatCamera: запись не началась — $e');
      ChatHaptics.error();
      _busy = false;
    }
  }

  Future<void> _stopVideo() async {
    final c = _cam;
    if (c == null) return;
    if (!_recording) {
      _stopRequested = _busy;
      return;
    }
    _stopRequested = false;
    _ring.stop();
    setState(() => _recording = false);
    try {
      final f = await c.stopVideoRecording();
      if (!mounted) return;
      // Видео короче полсекунды — промах, считаем это касанием: снимаем фото.
      final heldMs = (_ring.value * widget.maxVideo.inMilliseconds).round();
      if (heldMs < 500) {
        _ring.value = 0;
        _busy = false;
        await _takePhoto();
        return;
      }
      ChatHaptics.drop();
      Navigator.of(context).pop(ChatShot(f, video: true));
    } catch (e) {
      debugPrint('ChatCamera: запись не остановилась — $e');
      _ring.value = 0;
      _busy = false;
    }
  }

  String _clock(double v) {
    final s = (v * widget.maxVideo.inSeconds).floor();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cam = _cam;
    final calm = MediaQuery.disableAnimationsOf(context);
    final white = TextStyle(fontFamily: ProfileTheme.bodyFont, color: Colors.white);

    Widget preview() {
      if (_failed) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(LocaleService.current.cameraPermissionDenied,
                textAlign: TextAlign.center, style: white.copyWith(fontSize: 14, color: Colors.white70)),
          ),
        );
      }
      if (cam == null || !cam.value.isInitialized) return const SizedBox.expand();
      return LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        double base = 1;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _focusTo(d.localPosition, size),
          onScaleStart: (_) => base = _zoom,
          onScaleUpdate: (d) {
            if (d.pointerCount > 1) _setZoom(base * d.scale);
          },
          child: ClipRect(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: cam.value.previewSize?.height ?? 1,
                height: cam.value.previewSize?.width ?? 1,
                child: CameraPreview(cam),
              ),
            ),
          ),
        );
      });
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Кадр проявляется мягко, когда камера поднялась или сменилась линза.
          AnimatedSwitcher(
            duration: Duration(milliseconds: calm ? 0 : 260),
            child: KeyedSubtree(key: ValueKey(cam), child: preview()),
          ),
          // Кольцо наведения резкости.
          if (_focusAt != null)
            AnimatedBuilder(
              animation: _focus,
              builder: (_, _) {
                final t = _focus.value;
                final grow = Curves.easeOutCubic.transform((t / 0.4).clamp(0, 1));
                final fade = t < 0.6 ? 1.0 : 1 - (t - 0.6) / 0.4;
                final r = 44 - 10 * grow;
                return Positioned(
                  left: _focusAt!.dx - r,
                  top: _focusAt!.dy - r,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: fade.clamp(0, 1),
                      child: Container(
                        width: r * 2,
                        height: r * 2,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          // Вспышка снимка.
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _shutter,
              builder: (_, _) {
                final t = _shutter.value;
                final a = t == 0 ? 0.0 : (t < 0.3 ? t / 0.3 : 1 - (t - 0.3) / 0.7) * 0.55;
                return a <= 0 ? const SizedBox.shrink() : ColoredBox(color: Colors.white.withValues(alpha: a));
              },
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                  child: Row(
                    children: [
                      _GlassButton(
                        key: const ValueKey('cam-close'),
                        icon: Icons.close_rounded,
                        onTap: () {
                          ChatHaptics.close();
                          Navigator.of(context).pop();
                        },
                      ),
                      const Spacer(),
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 200),
                        opacity: _recording ? 1 : 0,
                        child: _RecPill(
                          ring: _ring,
                          label: _clock,
                          style: white,
                        ),
                      ),
                      const Spacer(),
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 200),
                        opacity: _recording ? 0 : 1,
                        child: _GlassButton(
                          key: const ValueKey('cam-flash'),
                          icon: switch (_flash) {
                            FlashMode.auto => Icons.flash_auto_rounded,
                            FlashMode.always => Icons.flash_on_rounded,
                            _ => Icons.flash_off_rounded,
                          },
                          onTap: _recording ? null : _toggleFlash,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                // Приближение — плашкой над кнопкой, только когда оно не 1×.
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: _zoom > _minZoom + 0.05 ? 1 : 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(999)),
                    child: Text('${(_zoom / _minZoom).toStringAsFixed(1)}×',
                        style: white.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(height: 10),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOutCubic,
                  opacity: _hint && !_failed ? 1 : 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(color: const Color(0x73000000), borderRadius: BorderRadius.circular(999)),
                    child: Text(trKey('ca.camHint'), style: white.copyWith(fontSize: 12.5)),
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 96,
                  child: Row(
                    children: [
                      const Expanded(child: SizedBox()),
                      GestureDetector(
                        key: const ValueKey('cam-shutter'),
                        onTapDown: (_) => _press.forward(),
                        onTapCancel: () => _press.reverse(),
                        onTap: () {
                          _press.reverse();
                          _takePhoto();
                        },
                        onLongPressStart: (d) {
                          _press.reverse();
                          _startVideo(d.globalPosition.dy);
                        },
                        onLongPressMoveUpdate: (d) {
                          if (!_recording) return;
                          // Вверх на 300 точек — от начального до самого близкого.
                          final up = ((_holdStartY - d.globalPosition.dy) / 300).clamp(0.0, 1.0);
                          _setZoom(_zoomAtStart + (_maxZoom - _zoomAtStart) * up);
                        },
                        onLongPressEnd: (_) => _stopVideo(),
                        onLongPressCancel: _stopVideo,
                        child: AnimatedBuilder(
                          animation: Listenable.merge([_ring, _press]),
                          builder: (_, _) => Transform.scale(
                            scale: (_recording ? 1.18 : 1) - 0.06 * _press.value,
                            child: CustomPaint(
                              size: const Size(84, 84),
                              painter: _ShutterPainter(
                                accent: cs.primary,
                                progress: _ring.value,
                                recording: _recording,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 200),
                            opacity: _recording || _cameras.length < 2 ? 0 : 1,
                            child: _GlassButton(
                              key: const ValueKey('cam-flip'),
                              icon: Icons.cameraswitch_rounded,
                              onTap: _recording ? null : _flip,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  const _GlassButton({super.key, required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0x40000000),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 48, height: 48, child: Icon(icon, color: Colors.white)),
        ),
      );
}

/// «● 0:12» сверху на время записи; точка мягко дышит от того же кольца.
class _RecPill extends StatelessWidget {
  const _RecPill({required this.ring, required this.label, required this.style});
  final Animation<double> ring;
  final String Function(double) label;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: ring,
        builder: (_, _) {
          final secs = ring.value * ((ring as AnimationController).duration?.inMilliseconds ?? 1) / 1000;
          final beat = 0.55 + 0.45 * (0.5 + 0.5 * math.cos(secs * math.pi * 2));
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(999)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  opacity: beat,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(color: Color(0xFFFF4D4D), shape: BoxShape.circle),
                  ),
                ),
                const SizedBox(width: 8),
                Text(label(ring.value),
                    style: style.copyWith(
                        fontSize: 14, fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
          );
        },
      );
}

class _ShutterPainter extends CustomPainter {
  _ShutterPainter({required this.accent, required this.progress, required this.recording});

  final Color accent;
  final double progress;
  final bool recording;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(
      c,
      r - 2.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Colors.white.withValues(alpha: recording ? 0.35 : 0.95),
    );
    if (recording) {
      // На записи середина — скруглённый квадрат цвета записи.
      final s = r * 0.62;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: s, height: s), Radius.circular(s * 0.28)),
        Paint()..color = const Color(0xFFFF4D4D),
      );
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r - 2.5),
        -math.pi / 2,
        math.pi * 2 * progress,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 4
          ..color = const Color(0xFFFF4D4D),
      );
    } else {
      canvas.drawCircle(c, r - 9, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_ShutterPainter old) =>
      old.progress != progress || old.recording != recording || old.accent != accent;
}
