import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/reels/reels_proxy.dart';

/// Лента TikTok из России висела на «Собираем ленту…»: телефон ходил прямо
/// на посредника в Contabo, и операторы замораживали соединение после
/// 15–20 КБ, как любое с зарубежным хостингом (обращение 696, 04.12.2026).
/// Вход теперь на нашем российском сервере и по имени в нашем домене.
void main() {
  test('посредник — по имени в нашем домене, а не по адресу', () {
    final uri = Uri.parse(ReelsProxy.url);
    expect(uri.host, 'reels-proxy.togetherly.day');
    expect(RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(uri.host), isFalse);
    expect(uri.port, 8899);
  });

  test('адреса зарубежного посредника в приложении нет', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.startsWith('//') || line.startsWith('///')) continue;
        if (line.contains('169.58.6.158')) hits.add('${f.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty);
  });
}
