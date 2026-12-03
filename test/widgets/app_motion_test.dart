import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/app_motion.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/settings/app_motion_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Переключатель «Анимации» в настройках оформления (обращение 03.12.2026:
/// на слабом телефоне анимация сундука тормозит). Выключенный, он действует
/// как системное «убрать анимации»: всё, что смотрит на
/// `MediaQuery.disableAnimations`, встаёт само.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLanguage(AppLanguage.ru);
    AppMotion.instance.debugReset();
  });

  bool? seen;
  Widget probe() => Builder(builder: (c) {
        seen = MediaQuery.disableAnimationsOf(c);
        return const SizedBox();
      });

  testWidgets('выключенные анимации видны всем экранам как системные', (t) async {
    await AppMotion.instance.setOff(true);
    await t.pumpWidget(MaterialApp(builder: (c, w) => AppMotionScope(child: w!), home: probe()));
    expect(seen, isTrue);
    await AppMotion.instance.setOff(false);
    await t.pump();
    expect(seen, isFalse);
  });

  testWidgets('системное «убрать анимации» переключатель не перебивает', (t) async {
    await t.pumpWidget(MaterialApp(
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(disableAnimations: true),
        child: AppMotionScope(child: w!),
      ),
      home: probe(),
    ));
    expect(seen, isTrue);
  });

  test('выбор помнится после перезапуска', () async {
    await AppMotion.instance.setOff(true);
    AppMotion.instance.debugReset();
    expect(AppMotion.instance.off.value, isFalse);
    await AppMotion.instance.load();
    expect(AppMotion.instance.off.value, isTrue);
  });

  testWidgets('строка настроек: тумблер включён, нажатие выключает анимации', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: AppMotionRow())));
    expect(find.text('Анимации'), findsOneWidget);
    expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
    await t.tap(find.byType(Switch));
    await t.pump();
    expect(AppMotion.instance.off.value, isTrue);
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
  });
}
