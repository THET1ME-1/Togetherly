import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/ads_start.dart';
import 'package:love_app/services/plus_service.dart';
import 'package:love_app/services/pocketbase_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Токен без подписи: клиенту хватает срока и номера человека.
const _auth = '{"token":"eyJhbGciOiJIUzI1NiJ9.eyJleHAiOjQxMDI0NDQ4MDAsImlkIjoidTEiLCJ0eXBlIjoiYXV0aCIsImNvbGxlY3Rpb25JZCI6InVzZXJzIn0.x",'
    '"model":{"id":"u1","collectionId":"users","collectionName":"users"}}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var boots = 0;

  Future<void> human({required bool plus}) async {
    SharedPreferences.setMockInitialValues({
      'pb_auth': _auth,
      'plus_active': plus,
      'plus_active_uid': 'u1',
    });
    await PocketBaseService().init();
    boots = 0;
    AdsStart.debugReset(armed: true, boot: () async => boots++);
  }

  tearDown(AdsStart.debugReset);

  test('с Togetherly+ модуль на входе не запускается; сам открыл ролик — поднимется', () async {
    await human(plus: true);
    await AdsStart.onLaunch();
    expect(PlusService.instance.active, isTrue);
    expect(AdsStart.started, isFalse);
    expect(boots, 0);
    await AdsStart.ensure(now: true);
    expect(boots, 1);
  });

  test('без main (тесты, фоновые входы) модуля нет', () async {
    AdsStart.debugReset(boot: () async => boots++);
    boots = 0;
    await AdsStart.ensure();
    expect(boots, 0);
  });

  test('поднимается один раз, сколько бы реклам ни грузилось', () async {
    AdsStart.debugReset(armed: true, boot: () async => boots++);
    boots = 0;
    await Future.wait([AdsStart.ensure(), AdsStart.ensure(now: true), AdsStart.ensure()]);
    await AdsStart.ensure();
    expect(boots, 1);
  });

  test('реклама нигде не грузится мимо AdsStart, Яндекс сам не стартует', () {
    for (final f in [
      'lib/services/rewarded_ad_service.dart',
      'lib/services/interstitial_ad_service.dart',
      'lib/widgets/common/ad_banner.dart',
    ]) {
      final src = File(f).readAsStringSync();
      final ensure = src.indexOf('AdsStart.ensure(');
      expect(ensure, greaterThan(0), reason: f);
      expect(ensure, lessThan(src.indexOf('AdPlatform.yandexAllowed()', ensure)), reason: f);
    }
    final banner = File('lib/widgets/common/ad_banner.dart').readAsStringSync();
    final load = banner.substring(banner.indexOf('Future<void> _loadCascade()'));
    expect(load.indexOf('PlusService.instance.active'), lessThan(load.indexOf('AdsStart.ensure(')));
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('YandexAdsInitializeProvider'));
    expect(manifest, contains('AUTOMATIC_SDK_INITIALIZATION'));
  });
}
