import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/widget_tap_key.dart';

void main() {
  bool ok(String u, WidgetTapKey k) => k.allows(Uri.parse(u));
  const key = WidgetTapKey('s3cret');

  test('чужая ссылка не шлёт «Скучаю» и не ставит настроение', () {
    for (final u in ['loveapp://miss', 'loveapp://miss?k=', 'loveapp://miss?k=other', 'loveapp://mood?id=happy', 'loveapp://mood?id=happy&k=S3cret']) {
      expect(ok(u, key), isFalse, reason: u);
      expect(ok(u, WidgetTapKey.none), isFalse, reason: u);
    }
  });

  test('своё нажатие проходит, экраны открываются и без метки', () {
    expect(ok('loveapp://miss?k=s3cret', key), isTrue);
    expect(ok('loveapp://mood?id=happy&k=s3cret', key), isTrue);
    for (final u in ['loveapp://mood', 'loveapp://note', 'loveapp://open/chat', 'loveapp://draw?canvas=a']) {
      expect(ok(u, WidgetTapKey.none), isTrue, reason: u);
    }
  });

  test('сразу после обновления виджет ещё без метки — верим, подделке нет', () {
    const k = WidgetTapKey('new', fresh: true);
    expect(ok('loveapp://miss', k), isTrue);
    expect(ok('loveapp://miss?k=bad', k), isFalse);
  });

  test('виджеты iPhone не шлют действие без метки', () {
    for (final f in Directory('ios/TogetherlyWidget').listSync().whereType<File>().where((f) => f.path.endsWith('.swift'))) {
      final code = f.readAsLinesSync().where((l) => !l.trimLeft().startsWith('//')).join('\n');
      expect(RegExp(r'"loveapp://(miss|mood\?id)').hasMatch(code), isFalse, reason: '${f.path}: нужен TapLink');
    }
  });

  test('приёмники Android проверяют метку до того, как что-то сделать', () {
    for (final n in ['MissWidgetProvider', 'MoodTilesWidgetProvider']) {
      final s = File('android/app/src/main/kotlin/com/togetherly/love/$n.kt').readAsStringSync();
      final check = s.indexOf('TapKey.owns('), write = s.indexOf('prefs.edit()');
      expect(check, greaterThan(0), reason: n);
      expect(check, lessThan(write), reason: n);
      expect(s.contains('TapKey.sign('), isTrue, reason: n);
    }
  });
}
