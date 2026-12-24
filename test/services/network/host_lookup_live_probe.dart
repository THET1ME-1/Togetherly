// Зависшая сеть по-настоящему: сколько ждёт чтение файла, пока приложение
// открывает сорок соединений. Запуск — tool/hung_dns_check.sh.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/network/server_route.dart';

void main() {
  test('чтение файла при зависшем поиске адреса', () async {
    final old = Platform.environment['OLD'] == '1';
    final route = ServerRoute(
      loadSpareSince: () async => 0,
      saveSpareSince: (_) async {},
      onReached: () {},
      onMissed: () {},
    );
    final file = File('${Directory.systemTemp.path}/hung_probe.txt')..writeAsStringSync('из кэша');
    for (var i = 0; i < 40; i++) {
      final uri = Uri.parse('https://togetherly.day/$i');
      final task = old ? SecureSocket.startConnect('togetherly.day', 443) : route.connect(uri, null, null, null);
      unawaited(task.then((t) => t.socket).then<void>((s) => s.destroy()).catchError((_) {}));
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final w = Stopwatch()..start();
    final text = await file.readAsString().timeout(const Duration(seconds: 25), onTimeout: () => 'НЕ ДОЖДАЛИСЬ');
    // ignore: avoid_print
    print('${old ? 'БЫЛО' : 'СТАЛО'}: $text за ${w.elapsedMilliseconds} мс');
    exit(0);
  });
}
