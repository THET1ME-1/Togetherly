import 'package:flutter/material.dart';

/// Метки поверх шара. При повороте они только переезжают: сами не строятся и
/// не раскладываются заново, а нарисованное берётся из готового слоя.
class GlobePins extends StatelessWidget {
  const GlobePins({super.key, required this.moves, required this.at, required this.children});

  /// Что двигает шар.
  final Listenable moves;

  /// Левый верхний угол метки [i] в этот кадр; null — на обратной стороне.
  final Offset? Function(int i) at;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Flow(delegate: _Pins(moves, at), children: children);
}

class _Pins extends FlowDelegate {
  _Pins(this.moves, this.at) : super(repaint: moves);

  final Listenable moves;
  final Offset? Function(int i) at;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) => const BoxConstraints();

  @override
  void paintChildren(FlowPaintingContext context) {
    for (var i = 0; i < context.childCount; i++) {
      final p = at(i);
      if (p != null) context.paintChild(i, transform: Matrix4.translationValues(p.dx, p.dy, 0));
    }
  }

  @override
  bool shouldRepaint(covariant _Pins old) => true;
}

/// Строит заново, только когда меняется [pick], а не на каждый кадр [on].
class RebuildWhen<T> extends StatefulWidget {
  const RebuildWhen({super.key, required this.on, required this.pick, required this.builder});

  final Listenable on;
  final T Function() pick;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<RebuildWhen<T>> createState() => _RebuildWhenState<T>();
}

class _RebuildWhenState<T> extends State<RebuildWhen<T>> {
  late T _value;

  @override
  void initState() {
    super.initState();
    widget.on.addListener(_check);
  }

  @override
  void didUpdateWidget(covariant RebuildWhen<T> old) {
    super.didUpdateWidget(old);
    old.on.removeListener(_check);
    widget.on.addListener(_check);
  }

  @override
  void dispose() {
    widget.on.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (mounted && widget.pick() != _value) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value = widget.pick());
}
