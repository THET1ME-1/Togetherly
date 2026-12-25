import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/fortune_service.dart';
import 'package:love_app/services/launch_meter.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('сводка уходит раз в день и только тем, кому открыто гадание', (tester) async {
    PackageInfo.setMockInitialValues(
        appName: 'Togetherly', packageName: 'x', version: '1', buildNumber: '294', buildSignature: '');
    SharedPreferences.setMockInitialValues({'fortune_state_g': '{"on":true,"page":"v3939bcfdc5ac"}'});
    final sent = <Map<String, dynamic>>[];
    var ok = false;
    FortuneService.instance.debugSend = (b) async {
      sent.add(b);
      return ok ? {'ok': true} : {'net': true};
    };
    addTearDown(() => FortuneService.instance.debugSend = null);
    LaunchMeter.begin();
    Future<void> visit(String g) async {
      LaunchMeter.report(() => g);
      await tester.pump(LaunchMeter.window);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }

    await visit('g');
    expect(sent, hasLength(1));
    expect((sent.single['d'] as Map)['сборка'], '294');
    // Не дошло — следующий вход пробует снова.
    ok = true;
    await visit('g');
    expect(sent, hasLength(2));
    await visit('g');
    expect(sent, hasLength(2));
    await visit('чужая');
    expect(sent, hasLength(2));
  });

  test('сводка входа: длинные кадры, кто держал и когда', () {
    final s = LaunchSummary()
      ..add(at: 1000, ui: 5, raster: 8)
      ..add(at: 1200, ui: 120, raster: 10)
      ..add(at: 5400, ui: 4, raster: 50)
      ..add(at: 90000, ui: 900, raster: 900);
    expect(s.toJson(), {'кадров': 3, 'длинных': 2, 'поток': 1, 'растр': 1, 'худший': 120, 'потеряно': [120, 0, 50]});
  });
}
