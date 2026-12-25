import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Часть длинного экрана, которая встаёт в свой кадр: сверху вниз, по одной.
///
/// Экран из сотни надписей собирался одним кадром по 40–60 мс, и переход на
/// него начинался с рывка (замер на телефоне 120 Гц, 25.12.2026). По частям
/// тот же экран собирается за десяток кадров, пока едет переход.
///
/// Встав однажды, часть живёт как обычный виджет. [when] смотрится только при
/// рождении: `false` — собрать сразу.
class LateBuild extends StatefulWidget {
  const LateBuild({super.key, required this.builder, this.when = true, this.hold = 0});

  final WidgetBuilder builder;
  final bool when;

  /// Высота, которую часть занимает до своей очереди. В ленивом списке без
  /// неё список собрал бы все карточки разом.
  final double hold;

  /// Поставить всё, что ждёт: дальше экран прокрутят к одной из частей.
  static void revealAll() {
    final all = [..._line];
    _line.clear();
    for (final s in all) {
      s._reveal();
    }
  }

  static final List<_LateBuildState> _line = [];
  static bool _ticking = false;

  static void _tick() {
    if (_ticking) return;
    _ticking = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _ticking = false;
      if (_line.isEmpty) return;
      _line.removeAt(0)._reveal();
      if (_line.isNotEmpty) _tick();
    });
  }

  @override
  State<LateBuild> createState() => _LateBuildState();
}

class _LateBuildState extends State<LateBuild> {
  late bool _shown = !widget.when;

  @override
  void initState() {
    super.initState();
    if (_shown) return;
    LateBuild._line.add(this);
    LateBuild._tick();
  }

  void _reveal() {
    if (mounted && !_shown) setState(() => _shown = true);
  }

  @override
  void dispose() {
    LateBuild._line.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _shown ? widget.builder(context) : SizedBox(height: widget.hold);
}
