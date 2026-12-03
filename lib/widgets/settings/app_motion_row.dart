import 'package:flutter/material.dart';

import '../../dict_strings.dart';
import '../../services/app_motion.dart';
import '../settings_scaffold.dart';

/// Строка «Анимации» в разделе «Оформление»: тумблер включён, пока
/// анимации идут. Состояние своё ([AppMotion]), настройки его не передают.
class AppMotionRow extends StatelessWidget {
  const AppMotionRow({super.key});

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: motion.off,
      builder: (context, off, _) => SettingsRow(
        key: const ValueKey('settings-motion'),
        icon: Icons.animation_rounded,
        title: trKey('set.motionTitle'),
        subtitle: trKey('set.motionHint'),
        trailing: Switch(value: !off, onChanged: (on) => motion.setOff(!on)),
        onTap: () => motion.setOff(!off),
      ),
    );
  }
}
