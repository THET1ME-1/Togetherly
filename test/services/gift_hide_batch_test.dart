import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/gifts_service.dart';

/// Сервер принимает за раз не больше `MAX_IDS` номеров и лишние молча
/// отбрасывает. Приложение шлёт пачками [kGiftHideBatch]: разойдись числа,
/// полка пометила бы скрытыми подарки, которых сервер не тронул.
void main() {
  test('пачка приложения равна пределу сервера', () {
    final js = File('pocketbase/pb_hooks/gift_hide.js').readAsStringSync();
    final max = RegExp(r'const MAX_IDS = (\d+);').firstMatch(js)!.group(1);
    expect(kGiftHideBatch, int.parse(max!));
  });

  test('неотвеченный убранный подарок не всплывает листом получения', () {
    final src = File('lib/services/pb_data_service.dart').readAsStringSync();
    final start = src.indexOf('fetchIncomingGifts(');
    final body = src.substring(start, src.indexOf('fetchMissYouFor(', start));
    expect(body, contains('hidden != true'));
  });
}
