import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/widgets/petal_timer_dial.dart';

/// Колесо таймера в покое не держит экран на кадре за кадром (29.11.2026).
///
/// Запись кадров на телефоне владельца: верх главной шёл 120 кадров в
/// секунду при неподвижном экране. «Догоняющий» тикер колеса работал
/// вечно, хотя лепестки стоят и меняется только секунда раз в секунду; а
/// каждый кадр пересобирает весь экран. Тикер работает, пока лепесток едет,
/// и просыпается на смене секунды.
void main() {
  testWidgets('в покое колесо просит кадры только на смене секунды', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 280,
            height: 280,
            child: PetalTimerDial(startDate: DateTime(2024, 1, 1), theme: AppThemes.all.first),
          ),
        ),
      ),
    ));
    // Вступление доезжает.
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // Три секунды покоя по 120 обновлений экрана: сколько раз колесо просило кадр.
    var asked = 0;
    for (var i = 0; i < 360; i++) {
      if (tester.binding.hasScheduledFrame) asked++;
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(asked, lessThan(120), reason: 'просило кадр $asked раз из 360 — тикер не останавливается');
    await tester.pumpWidget(const SizedBox());
  });

  // Выборочный профиль на телефоне: в первые 7 с после запуска первым шёл
  // `_PetalDialPainter._drawText` — каждая перерисовка заново раскладывала
  // все надписи лепестков, а на смене секунды колесо перерисовывается
  // около 20 раз. Надписи, которые не поменялись, берутся готовыми.
  testWidgets('перерисовка колеса не раскладывает надписи заново', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 280,
            height: 280,
            child: PetalTimerDial(startDate: DateTime(2024, 1, 1), theme: AppThemes.all.first),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final before = PetalTimerDial.debugTextLayouts;
    // Крутим колесо пальцем: 30 перерисовок с теми же надписями.
    final center = tester.getCenter(find.byType(PetalTimerDial));
    final gesture = await tester.startGesture(center + const Offset(0, -100));
    for (var i = 0; i < 30; i++) {
      await gesture.moveBy(const Offset(6, 2));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 16));
    final made = PetalTimerDial.debugTextLayouts - before;
    expect(made, lessThan(20), reason: 'разложено $made надписей за 30 перерисовок');
    await tester.pumpWidget(const SizedBox());
  });
}
