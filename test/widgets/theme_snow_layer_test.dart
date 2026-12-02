import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/snow_fall.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/widgets/common/ambient_clock.dart';
import 'package:love_app/widgets/theme/theme_snow_layer.dart';

/// Пойманный снежок не должен пропадать навсегда. Жалоба 02.12.2026: «снежки
/// больше не падают, у одного падают, у другого нет». Номера снежков идут по
/// кругу в час и начинаются заново при смене темы, а список пойманных
/// оставался прежним.
void main() {
  const size = Size(800, 600);
  var now = Duration.zero;

  setUp(() {
    now = Duration.zero;
    AmbientClock.debugNow = () => now;
  });
  tearDown(AmbientClock.debugReset);

  Future<void> to(WidgetTester t, double seconds) async {
    now = Duration(microseconds: (seconds * 1e6).round());
    await t.pump(const Duration(milliseconds: 40));
  }

  int balls() => find.byType(Image).evaluate().length;

  Widget app(GlobalKey key, AppTheme theme) => MaterialApp(home: ThemeSnowLayer(key: key, theme: theme));

  Future<GlobalKey<ThemeSnowLayerState>> catchFirst(WidgetTester t) async {
    final key = GlobalKey<ThemeSnowLayerState>();
    await t.pumpWidget(app(key, AppThemes.newYear));
    await to(t, 8);
    final ball = snowballsAt(size, 8, const {}).single;
    expect(key.currentState!.catchAt(ball.at), isTrue);
    await to(t, 8.04);
    expect(balls(), 0, reason: 'пойманный исчез');
    return key;
  }

  testWidgets('пойманный снежок на этом круге больше не показывается', (t) async {
    await catchFirst(t);
    await to(t, 8.5);
    expect(balls(), 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('на следующем часу снежок с тем же номером падает снова', (t) async {
    await catchFirst(t);
    await to(t, 3608);
    expect(balls(), 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('возврат к теме со снегом начинает снежки заново', (t) async {
    final key = await catchFirst(t);
    await t.pumpWidget(app(key, AppThemes.byIndex(0)));
    await t.pump(const Duration(milliseconds: 40));
    await t.pumpWidget(app(key, AppThemes.newYear));
    await to(t, 16.04);
    expect(balls(), 1);
    await t.pumpWidget(const SizedBox());
  });
}
