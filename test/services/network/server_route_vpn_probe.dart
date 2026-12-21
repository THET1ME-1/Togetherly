// Живая проверка запасного пути через настоящий VPN (Xray), который ведёт
// соединение по имени из TLS, а не по адресу. Без телефона.
//
//   flutter test test/services/network/server_route_vpn_probe.dart
//
// Имя без `_test`: в общий прогон не входит. Нужен запущенный Xray с двумя
// входами на 127.0.0.1: 20443 — «телефон идёт на edge.togetherly.day»,
// 20444 — «телефон идёт на togetherly.day». На сервере VPN включён sniffing, а
// дорога к togetherly.day ведёт в никуда, как у людей с зарубежным VPN.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/network/server_route.dart';

ServerRoute _route(Set<String> spareServes) => ServerRoute(
      spareServes: spareServes,
      loadSpareSince: () async => 0,
      saveSpareSince: (_) async {},
      onReached: () {},
      onMissed: () {},
    );

/// Весь трафик приложения уходит в VPN, как на телефоне.
Future<T> _throughVpn<T>(Future<T> Function() body) => IOOverrides.runZoned(
      body,
      socketStartConnect: (host, port, {sourceAddress, int sourcePort = 0}) => Zone.root.run(
        () => Socket.startConnect('127.0.0.1', host == 'edge.togetherly.day' ? 20443 : 20444),
      ),
    );

Future<(int, int)> _get(String path) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse('https://togetherly.day$path'));
    final response = await request.close().timeout(const Duration(seconds: 25));
    final bytes = await response.fold<int>(0, (sum, part) => sum + part.length);
    return (response.statusCode, bytes);
  } finally {
    client.close(force: true);
  }
}

void main() {
  setUp(() => HttpOverrides.global = ServerRouteOverrides());
  tearDown(() => HttpOverrides.global = null);

  test('как было: запасной называет togetherly.day — VPN уводит в никуда', () async {
    ServerRoute.instance = _route(const {});
    await _throughVpn(() async {
      final watch = Stopwatch()..start();
      await expectLater(_get('/api/health'), throwsA(anything));
      print('КАК БЫЛО: не загрузилось, ждали ${watch.elapsed.inSeconds} с');
    });
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('после правки: запрос, картинка и веб-сокет доходят', () async {
    ServerRoute.instance = ServerRoute(
      loadSpareSince: () async => 0,
      saveSpareSince: (_) async {},
      onReached: () {},
      onMissed: () {},
    );
    await _throughVpn(() async {
      final watch = Stopwatch()..start();
      expect((await _get('/api/health')).$1, 200);
      print('ПОСЛЕ ПРАВКИ: первый запрос за ${watch.elapsedMilliseconds} мс');
      expect(ServerRoute.instance.onSpare, isTrue);
      watch.reset();
      final (code, bytes) = await _get('/watch/room/ny/tree-wide.jpg?v=2');
      expect(code, 200);
      expect(bytes, greaterThan(200000));
      print('ПОСЛЕ ПРАВКИ: картинка $bytes байт за ${watch.elapsedMilliseconds} мс');
      watch.reset();
      final socket = await WebSocket.connect('wss://togetherly.day/connection/websocket')
          .timeout(const Duration(seconds: 25));
      print('ПОСЛЕ ПРАВКИ: чат подключился за ${watch.elapsedMilliseconds} мс');
      await socket.close();
    });
  }, timeout: const Timeout(Duration(minutes: 1)));
}
