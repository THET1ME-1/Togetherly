import 'package:flutter/widgets.dart';

/// Столбец, который собирается по частям: сперва то, что видно, остальное — по
/// одному ребёнку за кадр. Длинный экран не держит кадр своей первой сборкой.
///
/// Верх стоит на месте: дети прибавляются только снизу. После первой сборки
/// это обычный столбец.
class StagedColumn extends StatefulWidget {
  const StagedColumn({
    super.key,
    required this.children,
    this.first = 4,
    this.delay = Duration.zero,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final List<Widget> children;

  /// Сколько детей видно сразу.
  final int first;

  /// Сколько ждать перед остальными: экран ещё едет.
  final Duration delay;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  State<StagedColumn> createState() => _StagedColumnState();
}

class _StagedColumnState extends State<StagedColumn> {
  late int _shown = widget.first;

  /// Собран однажды — дальше все дети сразу, сколько бы их ни прибавилось.
  late bool _whole = _shown >= widget.children.length;

  @override
  void initState() {
    super.initState();
    if (_whole) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (widget.delay > Duration.zero) await Future<void>.delayed(widget.delay);
      _next();
    });
  }

  void _next() {
    if (!mounted || _whole) return;
    setState(() => _whole = ++_shown >= widget.children.length);
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: widget.crossAxisAlignment,
        // Детей могло стать меньше, пока столбец собирался (сменился сундук).
        children: _whole || _shown >= widget.children.length ? widget.children : widget.children.sublist(0, _shown),
      );
}
