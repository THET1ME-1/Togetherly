import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/app_zone.dart';
import 'package:love_app/widgets/settings/time_zone_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Выбор часового пояса в настройках приложения (12.12.2026): строка в
/// «Оформлении» и экран со списком городов и поиском.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppZone.instance.load();
    await AppZone.instance.set(null);
  });

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(320 * 3, 640 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(1.3)),
        child: Scaffold(body: ListView(children: const [TimeZoneRow()])),
      ),
    ));
  }

  test('подпись смещения', () {
    expect(utcLabel(const Duration(hours: 3)), 'UTC+3');
    expect(utcLabel(const Duration(hours: -3, minutes: -30)), 'UTC−3:30');
    expect(utcLabel(Duration.zero), 'UTC');
    expect(utcLabel(const Duration(hours: 5, minutes: 45)), 'UTC+5:45');
  });

  testWidgets('найти город поиском, выбрать, вернуть как на телефоне', (t) async {
    await pump(t);
    await t.tap(find.byKey(const ValueKey('settings-time-zone')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('tz-auto')), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.enterText(find.byKey(const ValueKey('tz-search')), 'Tokyo');
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('tz-auto')), findsNothing);
    await t.tap(find.byKey(const ValueKey('tz-Asia/Tokyo')));
    await t.pumpAndSettle();
    expect(AppZone.instance.name.value, 'Asia/Tokyo');
    // Вернулись в настройки: строка показывает выбранный город.
    expect(find.textContaining('UTC+9'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('settings-time-zone')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tz-auto')));
    await t.pumpAndSettle();
    expect(AppZone.instance.name.value, isNull);
    expect(t.takeException(), isNull);
  });

  testWidgets('поиск без результатов говорит об этом', (t) async {
    await pump(t);
    await t.tap(find.byKey(const ValueKey('settings-time-zone')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('tz-search')), 'zzzzqq');
    await t.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    expect(t.takeException(), isNull);
  });
}
