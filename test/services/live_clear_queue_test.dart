import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/live_clear_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('без сети просьба ждёт и переживает закрытие приложения', () async {
    var net = false;
    final asked = <String>[];
    Future<bool> clear(String c, String u) async {
      asked.add('$c $u');
      return net;
    }

    expect(await LiveClearQueue(clear).add('pair_a_b', 'a'), isFalse);
    net = true;
    expect(await LiveClearQueue(clear).flush('a'), isTrue);
    expect(asked, ['pair_a_b a', 'pair_a_b a']);
    await LiveClearQueue(clear).flush('a');
    expect(asked.length, 2, reason: 'убранное второй раз не трогаем');
  });

  test('снова поделился — старая просьба точку не убирает', () async {
    final asked = <String>[];
    final q = LiveClearQueue((c, u) async {
      asked.add(c);
      return false;
    });
    await q.add('pair_a_b', 'a');
    await q.forget('pair_a_b', 'a');
    asked.clear();
    expect(await q.flush('a'), isTrue);
    expect(asked, isEmpty);
  });

  test('просьба другого аккаунта ждёт его', () async {
    var net = false;
    final asked = <String>[];
    final q = LiveClearQueue((c, u) async {
      asked.add(u);
      return net;
    });
    await q.add('pair_a_b', 'a');
    asked.clear();
    net = true;
    expect(await q.flush('z'), isTrue);
    expect(asked, isEmpty);
    expect(await q.flush('a'), isTrue);
    expect(asked, ['a']);
  });

  test('одновременные просьбы не теряются', () async {
    final done = <String>{};
    var net = false;
    final q = LiveClearQueue((c, u) async {
      await Future<void>.delayed(Duration.zero);
      if (net) done.add(c);
      return net;
    });
    await Future.wait([q.add('one', 'a'), q.add('two', 'a')]);
    net = true;
    await q.flush('a');
    expect(done, {'one', 'two'});
  });
}
