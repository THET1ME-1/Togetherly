import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../../dict_strings.dart' show trKey;
import '../../../services/chat/media_prep.dart';
import '../chat_haptics.dart';

/// Рисование поверх фото в окне отправки (скрепка, 12.12.2026): шесть цветов,
/// три толщины, шаг назад. Мазки лежат в точках самого снимка, поэтому итог
/// печётся в его разрешении (до 2560 по длинной стороне), а не в экранном.
/// Ответ — путь к новому PNG или null, если передумали.
Future<String?> openPhotoPaint(BuildContext context, String path, {ColorScheme? scheme}) {
  return Navigator.of(context).push<String>(PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => _PhotoPaintScreen(path: path, scheme: scheme ?? Theme.of(context).colorScheme),
    transitionsBuilder: (_, anim, _, child) =>
        FadeTransition(opacity: CurvedAnimation(parent: anim, curve: Curves.easeOutCubic), child: child),
  ));
}

class _Stroke {
  _Stroke(this.color, this.width);
  final Color color;

  /// Толщина в точках снимка.
  final double width;
  final List<Offset> points = [];
}

class _PhotoPaintScreen extends StatefulWidget {
  const _PhotoPaintScreen({required this.path, required this.scheme});
  final String path;
  final ColorScheme scheme;

  @override
  State<_PhotoPaintScreen> createState() => _PhotoPaintScreenState();
}

class _PhotoPaintScreenState extends State<_PhotoPaintScreen> {
  static const _colors = [
    Colors.white,
    Color(0xFF1D1416),
    Color(0xFFFE7E8B),
    Color(0xFFFFD54F),
    Color(0xFF66BB6A),
    Color(0xFF42A5F5),
  ];
  static const _widths = [4.0, 8.0, 16.0];

  ui.Image? _image;
  final List<_Stroke> _strokes = [];
  Color _color = _colors[2];
  double _width = _widths[1];
  bool _saving = false;

  /// Где снимок стоит на экране и во сколько раз он меньше настоящего.
  Rect _shown = Rect.zero;
  double get _scale => _image == null || _shown.width == 0 ? 1 : _image!.width / _shown.width;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final src = await imageSizeOf(widget.path);
    final fit = fitWithin(src, ChatQuality.sharp.maxSide);
    final bytes = await File(widget.path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes,
        targetWidth: fit.width.round(), targetHeight: fit.height.round());
    final frame = await codec.getNextFrame();
    if (mounted) setState(() => _image = frame.image);
  }

  Offset _toImage(Offset local) => (local - _shown.topLeft) * _scale;

  void _start(Offset local) {
    if (_image == null || !_shown.contains(local)) return;
    setState(() => _strokes.add(_Stroke(_color, _width * _scale)..points.add(_toImage(local))));
  }

  void _move(Offset local) {
    if (_strokes.isEmpty || _image == null) return;
    setState(() => _strokes.last.points.add(_toImage(local)));
  }

  Future<void> _done() async {
    final img = _image;
    if (img == null || _saving) return;
    if (_strokes.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _saving = true);
    ChatHaptics.send();
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawImage(img, Offset.zero, Paint());
    _paintStrokes(canvas, _strokes);
    final out = await rec.endRecording().toImage(img.width, img.height);
    final data = await out.toByteData(format: ui.ImageByteFormat.png);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/paint_${DateTime.now().microsecondsSinceEpoch}.png');
    await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
    if (mounted) Navigator.of(context).pop(file.path);
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final img = _image;
    return Scaffold(
      backgroundColor: const Color(0xFF120C0D),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: trKey('ca.close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: trKey('ca.undo'),
                    onPressed: _strokes.isEmpty
                        ? null
                        : () {
                            ChatHaptics.tap();
                            setState(() => _strokes.removeLast());
                          },
                    icon: Icon(Icons.undo_rounded, color: _strokes.isEmpty ? Colors.white30 : Colors.white),
                  ),
                  const SizedBox(width: 4),
                  FilledButton(
                    onPressed: img == null || _saving ? null : _done,
                    style: FilledButton.styleFrom(
                      backgroundColor: widget.scheme.primary,
                      foregroundColor: widget.scheme.onPrimary,
                      minimumSize: const Size(0, 44),
                    ),
                    child: Text(trKey('ca.done')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: img == null
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
                  : LayoutBuilder(builder: (context, box) {
                      final fitted = applyBoxFit(BoxFit.contain,
                          Size(img.width.toDouble(), img.height.toDouble()), box.biggest);
                      _shown = Alignment.center.inscribe(fitted.destination, Offset.zero & box.biggest);
                      return GestureDetector(
                        onPanStart: (d) => _start(d.localPosition),
                        onPanUpdate: (d) => _move(d.localPosition),
                        child: CustomPaint(
                          size: box.biggest,
                          painter: _ScreenPainter(img, _shown, _strokes, 1 / _scale),
                        ),
                      );
                    }),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Row(
                children: [
                  for (final c in _colors)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () {
                          ChatHaptics.tap();
                          setState(() => _color = c);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          width: c == _color ? 34 : 28,
                          height: c == _color ? 34 : 28,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: c == _color ? 3 : 1.5),
                          ),
                        ),
                      ),
                    ),
                  const Spacer(),
                  for (final w in _widths)
                    GestureDetector(
                      onTap: () {
                        ChatHaptics.tap();
                        setState(() => _width = w);
                      },
                      child: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: w == _width ? const Color(0x33FFFFFF) : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                        child: Container(
                          width: w + 4,
                          height: w + 4,
                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Мазки сглаженными кривыми: середины между точками — опорные, сами точки —
/// управляющие. Рука дрожит, линия — нет.
void _paintStrokes(Canvas canvas, List<_Stroke> strokes) {
  for (final s in strokes) {
    final paint = Paint()
      ..color = s.color
      ..strokeWidth = s.width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    final p = s.points;
    if (p.length == 1) {
      canvas.drawCircle(p.first, s.width / 2, paint..style = PaintingStyle.fill);
      continue;
    }
    final path = Path()..moveTo(p.first.dx, p.first.dy);
    for (var i = 1; i < p.length - 1; i++) {
      final mid = Offset((p[i].dx + p[i + 1].dx) / 2, (p[i].dy + p[i + 1].dy) / 2);
      path.quadraticBezierTo(p[i].dx, p[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(p.last.dx, p.last.dy);
    canvas.drawPath(path, paint);
  }
}

class _ScreenPainter extends CustomPainter {
  _ScreenPainter(this.image, this.shown, this.strokes, this.k);
  final ui.Image image;
  final Rect shown;
  final List<_Stroke> strokes;

  /// Из точек снимка в точки экрана.
  final double k;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      shown,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.save();
    canvas.clipRect(shown);
    canvas.translate(shown.left, shown.top);
    canvas.scale(k);
    _paintStrokes(canvas, strokes);
    canvas.restore();
  }

  // Мазок растёт на месте — список тот же, поэтому перерисовываем всегда,
  // пока рисуют; в покое кадры не идут (перерисовка только по setState).
  @override
  bool shouldRepaint(_ScreenPainter old) => true;
}
