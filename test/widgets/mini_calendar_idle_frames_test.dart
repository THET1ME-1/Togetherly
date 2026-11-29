import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/screens/mini_mood_calendar.dart';
import 'package:love_app/services/mood_service.dart';
import 'package:love_app/theme/app_theme.dart';

/// Полоса дней на главной в покое не держит экран на кадре за кадром
/// (29.11.2026).
///
/// Выборочный профиль на телефоне владельца: главная просила около 60
/// пустых кадров в секунду, первой в профиле стояла цепочка
/// `Ticker._tick → _DayCellState._onChaseTick`. Клетка «сегодня» плавно
/// заливается по мере дня, её доля растёт на 0,0001 раз в 8,6 с, а тикер
/// требовал кадр на каждом обновлении экрана без остановки — и каждый кадр
/// пересобирал весь экран. Тикер работает, пока заливка догоняет цель.
void main() {
  testWidgets('в покое полоса дней почти не просит кадров', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MiniMoodCalendar(moodService: MoodService(), theme: AppThemes.all.first),
      ),
    ));
    // Заливка «сегодня» доезжает.
    for (var i = 0; i < 180; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    var asked = 0;
    for (var i = 0; i < 360; i++) {
      if (tester.binding.hasScheduledFrame) asked++;
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(asked, lessThan(40), reason: 'просила кадр $asked раз из 360 — тикер «сегодня» не останавливается');
    await tester.pumpWidget(const SizedBox());
  });
}
