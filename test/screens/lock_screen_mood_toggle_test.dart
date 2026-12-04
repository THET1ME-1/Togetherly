import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/home_widget_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Обращение 697 (04.12.2026): «тумблер включён, а настроения на экране
/// блокировки не видно». Выключатель в листе уведомлений профиля только писал
/// настройку, а плашку рисует главная — со сменой настроения. Выключенная
/// плашка при этом висела до перезагрузки: её не убирал никто.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('переключение будит слушателей и пишет настройку', () async {
    SharedPreferences.setMockInitialValues({});
    final hws = HomeWidgetService.instance;
    var heard = 0;
    void listener() => heard++;
    hws.lockScreenMoodVersion.addListener(listener);
    await hws.setLockScreenMoodEnabled(true);
    expect(await hws.getLockScreenMoodEnabled(), isTrue);
    await hws.setLockScreenMoodEnabled(false);
    expect(await hws.getLockScreenMoodEnabled(), isFalse);
    expect(heard, 2);
    hws.lockScreenMoodVersion.removeListener(listener);
  });

  test('профиль переключает через службу и убирает плашку при выключении', () {
    final src = File('lib/screens/profile_screen.dart').readAsStringSync();
    final at = src.indexOf('Future<void> _setLockScreenMood(');
    expect(at, greaterThan(0));
    final body = src.substring(at, src.indexOf('\n  }\n', at));
    expect(body, contains('setLockScreenMoodEnabled('));
    expect(body, contains('MoodNotificationService.instance.hide()'));
  });

  test('главная перерисовывает плашку на переключение', () {
    final src = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(src, contains('lockScreenMoodVersion\n        .addListener(_onLockScreenMoodToggled)'));
    expect(src, contains('lockScreenMoodVersion\n        .removeListener(_onLockScreenMoodToggled)'));
  });
}
