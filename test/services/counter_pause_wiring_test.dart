import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Виджеты и уведомления считают дни сами, без приложения. Кто забудет про
/// паузу, в полночь покажет на день больше, чем экран.
void main() {
  String read(String f) => File(f).readAsStringSync();
  const kt = 'android/app/src/main/kotlin/com/togetherly/love';
  const swift = 'ios/TogetherlyWidget';

  test('каждый виджет, который считает от метки, знает о паузе', () {
    for (final f in [
      '$kt/DaysCounterWidgetProvider.kt',
      '$kt/PetalTimerWidgetProvider.kt',
      '$kt/YearRingWidgetProvider.kt',
      '$kt/YearGridWidgetProvider.kt',
      '$swift/DaysStreakStatsWidgets.swift',
      '$swift/TimerWidgets.swift',
      '$swift/YearWidgets.swift',
      '$swift/TogetherWidget.swift',
      '$swift/LockScreenWidgets.swift',
    ]) {
      expect(read(f), contains('frozen_ms'), reason: f);
    }
  });

  test('другого счёта от метки нет', () {
    for (final f in [...Directory(kt).listSync(recursive: true), ...Directory(swift).listSync(recursive: true)].whereType<File>()) {
      final p = f.path;
      if (!p.endsWith('.kt') && !p.endsWith('.swift')) continue;
      final s = f.readAsStringSync();
      if (RegExp(r'[_}]start_ms').hasMatch(s)) expect(s, contains('frozen_ms'), reason: p);
    }
  });

  test('на паузе уведомление со счётом молчит, годовщина не поздравляет', () {
    final days = read('lib/services/days_together_notification_service.dart');
    final refresh = days.substring(days.indexOf('Future<void> _refresh()'));
    expect(refresh.indexOf('if (_pauses.isPaused) return _cancel();'), inInclusiveRange(0, refresh.indexOf('_show(')));
    expect(read('lib/services/celebration_notification_service.dart'), contains('anniversaryDate != null && !paused'));
    expect(read('lib/screens/home_screen.dart'), contains('!_timerService.couplePauses.isPaused &&'));
  });
}
