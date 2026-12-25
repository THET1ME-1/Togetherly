import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const dir = 'android/app/src/main/kotlin/com/togetherly/love';
  String read(String f) => File('$dir/$f').readAsStringSync();

  // 26.12.2026: установщик открыл приложение вторым окном, рядом с живым. Обе
  // копии жили в одном процессе и делили общие мосты, вторая забирала стол
  // гадания, а первая писала «Гадание не загрузилось. Проверь интернет».
  test('вторая копия приложения уступает живой и не трогает её мосты', () {
    final s = read('MainActivity.kt');
    final create = s.substring(s.indexOf('override fun onCreate'), s.indexOf('override fun onNewIntent'));
    expect(create, contains('comeForward()'));
    expect(create.indexOf('comeForward()'), lessThan(create.indexOf('super.onCreate')), reason: 'решить до движка');
    final engine = s.substring(s.indexOf('override fun configureFlutterEngine'));
    expect(engine.indexOf('if (extra) return'), inInclusiveRange(0, engine.indexOf('super.configureFlutterEngine')));
    final destroy = s.substring(s.indexOf('override fun onDestroy'), s.indexOf('override fun configureFlutterEngine'));
    expect(destroy.indexOf('alive.get() === this'), inInclusiveRange(0, destroy.indexOf('ReelsInviteBridge.detach()')));
  });

  test('стол гадания слушает только того, кто его завёл', () {
    final stage = read('fortune/FortuneStage.kt');
    expect(stage, contains('m.replyTo != home'));
    final door = read('fortune/FortuneDoor.kt');
    final tell = door.substring(door.indexOf('private fun tell('), door.indexOf('private fun bind('));
    expect('replyTo = inbox'.allMatches(tell).length, 2, reason: 'каждая просьба подписана');
  });
}
