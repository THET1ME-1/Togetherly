import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/chat/sticker_fx/sticker_fx_queue.dart';

/// Оба скинули стикеры разом (25.12.2026, вопрос владельца): эффекты играют
/// по очереди, ни один не обрывает другой и не теряется.
void main() {
  late ValueNotifier<String?> playing;
  late List<String> log;
  late Map<String, Completer<bool>> prep;
  late Set<String> onScreen;
  late StickerFxQueue q;

  setUp(() {
    playing = ValueNotifier(null);
    log = [];
    prep = {};
    onScreen = {'a', 'b', 'c', 'd'};
    q = StickerFxQueue(
      playing: playing,
      onScreen: (id) => onScreen.contains(id),
      start: (id, {required auto}) async {
        log.add(auto ? id : '$id!');
        final ok = await (prep[id] = Completer<bool>()).future;
        if (ok) playing.value = id;
        return ok;
      },
      cancel: () {
        for (final p in prep.values) {
          if (!p.isCompleted) p.complete(false);
        }
        playing.value = null;
      },
    );
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);
  Future<void> begin(String id) async {
    prep[id]!.complete(true);
    await settle();
  }

  Future<void> end() async {
    playing.value = null;
    await settle();
  }

  test('второй ждёт, пока первый готовится и играет', () async {
    q.add('a', 1);
    q.add('b', 2);
    await settle();
    expect(log, ['a']);
    await begin('a');
    expect(log, ['a']);
    await end();
    expect(log, ['a', 'b']);
  });

  test('очередь — по времени отправки, а не по приходу', () async {
    q.add('a', 1);
    q.add('c', 3);
    q.add('b', 2);
    await settle();
    await begin('a');
    await end();
    await begin('b');
    await end();
    expect(log, ['a', 'b', 'c']);
  });

  test('один и тот же дважды не встаёт', () async {
    q.add('a', 1);
    q.add('a', 1);
    q.add('b', 2);
    q.add('b', 2);
    await settle();
    await begin('a');
    await end();
    await begin('b');
    await end();
    expect(log, ['a', 'b']);
  });

  test('касание — сразу, а недоигранная подготовка возвращается', () async {
    q.add('a', 1);
    await settle();
    q.tap('b');
    await settle();
    expect(log, ['a', 'b!']);
    await begin('b');
    await end();
    expect(log, ['a', 'b!', 'a']);
  });

  test('касание обрывает играющий, тот второй раз не играет', () async {
    q.add('a', 1);
    await settle();
    await begin('a');
    q.tap('b');
    await settle();
    await begin('b');
    await end();
    expect(log, ['a', 'b!']);
  });

  test('касание того, что уже играет, его не перезапускает', () async {
    q.add('a', 1);
    await settle();
    await begin('a');
    q.tap('a');
    await settle();
    expect(log, ['a']);
    expect(playing.value, 'a');
  });

  test('видимые — раньше тех, что выше экрана', () async {
    onScreen = {'b', 'c'};
    q.add('b', 2);
    q.add('a', 1);
    q.add('c', 3);
    await settle();
    await begin('b');
    await end();
    expect(log, ['b', 'c']);
  });

  test('не показался — сыграет, когда до него долистают', () async {
    q.add('a', 1);
    await settle();
    prep['a']!.complete(false);
    await settle();
    expect(log, ['a']);
    onScreen = {};
    q.retryMissed();
    await settle();
    expect(log, ['a']);
    onScreen = {'a'};
    q.retryMissed();
    await settle();
    expect(log, ['a', 'a']);
    await begin('a');
    await end();
    q.retryMissed();
    await settle();
    expect(log, ['a', 'a']);
  });

  test('чат закрыли — очередь молчит', () async {
    q.add('a', 1);
    q.add('b', 2);
    await settle();
    q.dispose();
    prep['a']!.complete(false);
    await settle();
    expect(log, ['a']);
  });
}
