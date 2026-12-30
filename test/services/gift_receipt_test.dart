import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:love_app/services/plus_service.dart';

// Чек подарка Togetherly+ уходит с адресатом, откуда бы его ни прислал магазин,
// и адресат не теряется, пока сервер подарок не принял (30.12.2026: деньги
// списаны, подруге доступ не открылся).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final plus = PlusService.instance;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('принятый чек забирает адресата', () async {
    await plus.rememberGiftGroup('pair1');
    String? sent;
    await plus.withGiftGroup((group) async {
      sent = group;
      return {'ok': true};
    });
    expect(sent, 'pair1');
    expect(await plus.takeGiftGroup(), '');
  });

  test('отказ и обрыв возвращают адресата на место', () async {
    await plus.rememberGiftGroup('pair1');
    await plus.withGiftGroup((_) async => null);
    await plus.withGiftGroup((_) async => {'ok': false});
    await expectLater(
      plus.withGiftGroup((_) async => throw StateError('403')),
      throwsStateError,
    );
    expect(await plus.takeGiftGroup(), 'pair1');
  });

  test('пока чек был в пути, выбрали другого — его не затираем', () async {
    await plus.rememberGiftGroup('pair1');
    await plus.withGiftGroup((_) async {
      await plus.rememberGiftGroup('pair2');
      return null;
    });
    expect(await plus.takeGiftGroup(), 'pair2');
  });

  test('адресата подставляет сама отправка чека, а не экран', () {
    final service = File('lib/services/pb_coins_service.dart').readAsStringSync();
    expect(service, contains('withGiftGroup'));
  });
}
