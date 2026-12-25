import 'package:flutter/widgets.dart';

/// Лента главной, которая собирает блоки ниже экрана заранее и по одному.
///
/// Обычный список строит блок, когда тот подъезжает к краю экрана, то есть
/// прямо под пальцем: первое листание после входа рвалось на каждом блоке.
/// Здесь запас под экраном растёт на шаг раз в несколько кадров, пока не
/// накроет все блоки, и потом сжимается: собранные блоки живут сами
/// (`HomeBlockSlot`), держать их в раскладке незачем.
class HomeFeedView extends StatefulWidget {
  const HomeFeedView({super.key, required this.slivers, this.physics});

  final List<Widget> slivers;
  final ScrollPhysics? physics;

  static const double rest = 250;
  static const double step = 260;

  /// Лента воспоминаний внизу высокая; дальше неё блоков нет.
  static const double full = 3600;

  /// Кадров между шагами: собранный блок успевает нарисоваться.
  static const int framesPerStep = 3;

  @override
  State<HomeFeedView> createState() => _HomeFeedViewState();
}

class _HomeFeedViewState extends State<HomeFeedView> {
  final ValueNotifier<double> _ahead = ValueNotifier(HomeFeedView.rest);
  int _frames = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_grow);
  }

  @override
  void dispose() {
    _ahead.dispose();
    super.dispose();
  }

  void _grow(Duration _) {
    if (!mounted) return;
    if (++_frames % HomeFeedView.framesPerStep == 0) {
      if (_ahead.value >= HomeFeedView.full) {
        _ahead.value = HomeFeedView.rest;
        return;
      }
      _ahead.value += HomeFeedView.step;
    }
    WidgetsBinding.instance
      ..addPostFrameCallback(_grow)
      ..scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: _ahead,
        builder: (context, ahead, _) =>
            CustomScrollView(physics: widget.physics, cacheExtent: ahead, slivers: widget.slivers),
      );
}
