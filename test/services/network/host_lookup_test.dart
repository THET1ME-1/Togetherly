import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/network/host_lookup.dart';

/// Поиск адреса без сети висит до минуты и держит рабочий поток Dart, а в той
/// же очереди стоят чтение файлов и открытие базы (24.12.2026: 32 потока из 33
/// ждали адрес, приложение не запускалось, картинки из кэша не показывались).
void main() {
  final a = InternetAddress('10.0.0.1'), b = InternetAddress('10.0.0.2');

  late Map<String, Completer<List<InternetAddress>>> asked;
  late int started;
  late Map<String, String> saved;
  late DateTime now;

  HostLookup make({Map<String, String> known = const {}, int parallel = 4}) => HostLookup(
        resolve: (host) {
          started++;
          return (asked[host] = Completer()).future;
        },
        load: () async => known,
        save: (v) async => saved = v,
        remember: const {'ours.test'},
        parallel: parallel,
        now: () => now,
      );

  setUp(() {
    asked = {};
    started = 0;
    saved = {};
    now = DateTime(2026, 12, 24);
  });

  test('десятки соединений ищут адрес одним запросом', () async {
    final h = make();
    final all = [for (var i = 0; i < 40; i++) h.find('ours.test')];
    await pumpEventQueue();
    expect(started, 1);
    asked['ours.test']!.complete([a]);
    expect(await Future.wait(all), everyElement([a]));
    expect(saved, {'ours.test': '10.0.0.1'});
  });

  test('сразу после ответа новый поиск не нужен, позже нужен', () async {
    final h = make();
    final first = h.find('ours.test');
    await pumpEventQueue();
    asked['ours.test']!.complete([a]);
    await first;
    expect(await h.find('ours.test'), [a]);
    expect(started, 1);
    now = now.add(const Duration(minutes: 1));
    unawaited(h.find('ours.test'));
    await pumpEventQueue();
    expect(started, 2);
  });

  test('соединение не открылось — адрес ищется заново', () async {
    final h = make();
    final first = h.find('ours.test');
    await pumpEventQueue();
    asked['ours.test']!.complete([a]);
    await first;
    h.failed('ours.test');
    final again = h.find('ours.test');
    await pumpEventQueue();
    asked['ours.test']!.complete([b]);
    expect(await again, [b]);
  });

  test('ответа нет — берётся адрес с прошлого раза, поток занят один', () {
    fakeAsync((t) {
      final h = make(known: {'ours.test': '10.0.0.2'});
      h.load();
      t.flushMicrotasks();
      List<InternetAddress>? got;
      h.find('ours.test').then((v) => got = v);
      t.elapse(const Duration(seconds: 1));
      expect(got, isNull);
      t.elapse(const Duration(seconds: 2));
      expect(got, [b]);
      for (var i = 0; i < 30; i++) {
        h.find('ours.test').ignore();
      }
      t.elapse(const Duration(seconds: 5));
      expect(started, 1);
    });
  });

  test('ответа нет и адреса не знаем — обрыв в срок, а не вечное ожидание', () {
    fakeAsync((t) {
      final h = make();
      Object? error;
      h.find('new.test').then<void>((_) {}, onError: (Object e) { error = e; });
      t.elapse(const Duration(seconds: 16));
      expect(error, isA<SocketException>());
      // Прежний поиск ещё висит: второй поток на то же имя не занимаем.
      h.find('new.test').ignore();
      t.flushMicrotasks();
      expect(started, 1);
    });
  });

  test('поиск сорвался, а адрес с прошлого раза есть — идём по нему', () async {
    final h = make(known: {'ours.test': '10.0.0.2'});
    await h.load();
    final got = h.find('ours.test');
    await pumpEventQueue();
    asked['ours.test']!.completeError(const SocketException('нет сети'));
    expect(await got, [b]);
  });

  test('чужих имён сразу ищется не больше предела, наши не ждут', () async {
    final h = make(parallel: 2);
    for (final n in ['x1.test', 'x2.test', 'x3.test', 'x4.test', 'ours.test']) {
      h.find(n).ignore();
    }
    await pumpEventQueue();
    expect(asked.keys, ['x1.test', 'x2.test', 'ours.test']);
    asked['x1.test']!.complete([a]);
    await pumpEventQueue();
    expect(asked.keys, ['x1.test', 'x2.test', 'ours.test', 'x3.test']);
  });

  test('готовый адрес не ищется', () async {
    final h = make();
    expect((await h.find('127.0.0.1')).single.address, '127.0.0.1');
    expect(started, 0);
  });
}
