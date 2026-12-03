import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Переключатель «Анимации» в настройках оформления (обращение 03.12.2026:
/// на слабом телефоне анимация сундука тянулась до 30 с, и человек просил её
/// выключить).
///
/// Выключенный, он действует как системное «убрать анимации»: [AppMotionScope]
/// ставит `MediaQuery.disableAnimations`, и всё, что на него смотрит (сундук,
/// снег, Ту, ёлка, заставка), встаёт само. Новая анимация обязана смотреть
/// туда же, иначе переключатель её не выключит.
class AppMotion {
  AppMotion._();
  static final AppMotion instance = AppMotion._();

  static const String _key = 'app_motion_off';

  /// true — анимации выключены человеком.
  final ValueNotifier<bool> off = ValueNotifier(false);

  /// Прочитать выбор с телефона; до первого кадра, чтобы заставка уже знала.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    off.value = prefs.getBool(_key) ?? false;
  }

  Future<void> setOff(bool value) async {
    off.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, value);
  }

  @visibleForTesting
  void debugReset() => off.value = false;
}

/// Над всеми экранами (`MaterialApp.builder`): выключенные анимации видны
/// всем как системные. Системное «убрать анимации» переключатель не отменяет.
class AppMotionScope extends StatelessWidget {
  const AppMotionScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppMotion.instance.off,
      builder: (context, off, child) {
        if (!off) return child!;
        final data = MediaQuery.of(context);
        return MediaQuery(
          data: data.copyWith(disableAnimations: true),
          child: child!,
        );
      },
      child: child,
    );
  }
}
