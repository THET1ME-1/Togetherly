import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Сезонная заставка обязана идти по часам предпросмотра (`xtNow`), как ёлка
/// и сундук. 30.11.2026 тестер с днём предпросмотра 1 декабря не увидел
/// новогоднюю заставку: выбор и показ спрашивали настоящую дату телефона,
/// а запись заставки начинается с 1 декабря.
void main() {
  test('показ заставки при запуске спрашивает xtNow, а не DateTime.now', () {
    final src = File('lib/main.dart').readAsStringSync();
    final call = RegExp(r'prepareLaunch\(\s*([\w.]+\(\))').firstMatch(src);
    expect(call, isNotNull, reason: 'вызов prepareLaunch в main.dart');
    expect(call!.group(1)!.trim(), 'xtNow()');
  });

  test('автовыбор сезонной заставки спрашивает xtNow, а не DateTime.now', () {
    final src = File('lib/services/catalog_service.dart').readAsStringSync();
    final call = RegExp(r'autoSelect\(\s*\w+\s*,\s*([^\)]+\))\)').firstMatch(src);
    expect(call, isNotNull, reason: 'вызов autoSelect в catalog_service.dart');
    expect(call!.group(1)!.trim(), 'xtNow()');
  });

  test('лист выбора заставки проверяет её по тем же часам', () {
    final src = File('lib/widgets/launch_splash/launch_splash_picker.dart').readAsStringSync();
    expect(src.contains('readyForLaunch(DateTime.now())'), isFalse);
    expect(src.contains('readyForLaunch(xtNow())'), isTrue);
  });
}
