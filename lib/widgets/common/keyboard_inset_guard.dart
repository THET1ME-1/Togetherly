import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Открыта ли клавиатура на самом деле — отвечает MainActivity.kt.
const keyboardChannel = MethodChannel('love_app/keyboard');

/// Снимает место под клавиатуру, которой уже нет (Android, обращение 792).
///
/// Свернул приложение с открытой клавиатурой — движок Flutter мог не увидеть
/// конец её анимации. Тогда он держит прежнюю высоту до следующего открытия
/// клавиатуры, и нижняя половина экрана пустая и не нажимается. После возврата
/// спрашиваем у системы, видна ли клавиатура, и лишнюю высоту не показываем.
class KeyboardInsetGuard extends StatefulWidget {
  const KeyboardInsetGuard({super.key, required this.child});

  final Widget child;

  @override
  State<KeyboardInsetGuard> createState() => _KeyboardInsetGuardState();
}

class _KeyboardInsetGuardState extends State<KeyboardInsetGuard>
    with WidgetsBindingObserver {
  /// Высота, которой верить нельзя. Пришла другая — система ожила.
  double? _stale;
  final _timers = <Timer>[];

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (!_android) return;
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_onFocus);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeListener(_onFocus);
    _cancel();
    super.dispose();
  }

  void _cancel() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  /// Клавиатура выезжает и прячется до полсекунды, поэтому спрашиваем дважды.
  void _checkSoon() {
    _cancel();
    for (final ms in const [450, 1300]) {
      _timers.add(Timer(Duration(milliseconds: ms), _check));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkSoon();
  }

  /// Высота сдвинулась — система снова отвечает, дальше верим ей.
  @override
  void didChangeMetrics() {
    if (_stale != null && _raw != _stale) setState(() => _stale = null);
  }

  /// Поле снова в фокусе: клавиатура той же высоты новых размеров не пришлёт.
  void _onFocus() {
    if (_stale != null) _checkSoon();
  }

  double get _raw => View.of(context).viewInsets.bottom;

  Future<void> _check() async {
    if (!mounted || _raw <= 0) return;
    final bool? visible;
    try {
      visible = await keyboardChannel.invokeMethod<bool>('visible');
    } catch (_) {
      return;
    }
    if (!mounted || visible == null) return;
    final next = visible ? null : _raw;
    if (next != _stale) setState(() => _stale = next);
  }

  @override
  Widget build(BuildContext context) {
    // Обёртка стоит всегда: появись она на ходу, экраны собрались бы заново.
    final media = MediaQuery.of(context);
    final hide = _stale != null && _stale == View.of(context).viewInsets.bottom;
    return MediaQuery(
      data: hide ? media.removeViewInsets(removeBottom: true) : media,
      child: widget.child,
    );
  }
}
