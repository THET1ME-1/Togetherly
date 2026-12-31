import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Место блока главной в ленивом списке: блок не выгружается за краем экрана.
///
/// Блоки узнают свою высоту не сразу: карта ждёт настройки, гадание — стол из
/// памяти телефона, и до этого они пустые. Пока список выгружал их за экраном,
/// при листании вверх каждый рождался заново нулевым и через миг вырастал:
/// лента прыгала на сотни точек, и подняться к таймеру не получалось
/// (запись владельца 25.12.2026, сборка 293). Блоков единицы, держать их
/// живыми дешевле, чем собирать заново.
///
/// Анимации блока за экраном стоят: рисовать их некому.
class HomeBlockSlot extends StatefulWidget {
  const HomeBlockSlot({super.key, required this.child});

  final Widget child;

  @override
  State<HomeBlockSlot> createState() => _HomeBlockSlotState();
}

class _HomeBlockSlotState extends State<HomeBlockSlot> with AutomaticKeepAliveClientMixin {
  ScrollPosition? _position;
  bool _onScreen = true;
  bool _asked = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position == _position) return;
    _position?.removeListener(_onScroll);
    _position = position?..addListener(_onScroll);
  }

  @override
  void dispose() {
    _position?.removeListener(_onScroll);
    super.dispose();
  }

  /// Ушёл ли блок за экран, известно после раскладки этого же кадра.
  void _onScroll() {
    if (_asked) return;
    _asked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _asked = false;
      if (!mounted) return;
      final onScreen = !_parked();
      if (onScreen == _onScreen) return;
      setState(() => _onScreen = onScreen);
      if (onScreen) _finishGrowing();
    });
  }

  /// `AnimatedSize`, который застали за краем экрана, сам не дорастает: блок
  /// оставался обрезанным снизу, пока не перезапустят приложение (владелец
  /// 31.12.2026, плитка «Ваш 2026»). Новая раскладка продолжает анимацию.
  void _finishGrowing() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void visit(RenderObject node) {
        if (node is RenderAnimatedSize) node.markNeedsLayout();
        node.visitChildren(visit);
      }

      if (context.findRenderObject() case final root?) visit(root);
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  /// Список убрал блок с раскладки и держит его про запас.
  bool _parked() {
    RenderObject? node = context.findRenderObject();
    while (node != null) {
      final data = node.parentData;
      if (data is SliverMultiBoxAdaptorParentData) return data.keptAlive;
      node = node.parent;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return TickerMode(enabled: _onScreen, child: widget.child);
  }
}
