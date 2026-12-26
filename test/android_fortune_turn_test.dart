import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const dir = 'android/app/src/main/kotlin/com/togetherly/love/fortune';
  String read(String f) => File('$dir/$f').readAsStringSync();
  String cut(String s, String from, String to) {
    final a = s.indexOf(from);
    expect(a, isNonNegative, reason: from);
    return s.substring(a, s.indexOf(to, a + from.length));
  }

  // 26.12.2026: гадание закрывалось с ошибкой «child already has a parent».
  // Стол завели второй раз, прощание прежнего сняло уже новое окно, и страницу,
  // стоящую в нём, приложение ставило ещё и в отдельное окно.
  test('слова прежнего стола новый заход не трогают', () {
    final door = read('FortuneDoor.kt');
    final create = cut(door, 'private fun create(', 'private fun say(');
    expect(create.indexOf('turn++'), inInclusiveRange(0, create.indexOf('hang(act)')));
    expect(create, contains('putInt("turn", turn)'));
    final inbox = door.substring(door.indexOf('private val inbox'));
    expect(inbox.indexOf('b.getInt("turn") != turn) return'), inInclusiveRange(0, inbox.indexOf('when (m.what)')));

    final stage = read('FortuneStage.kt');
    expect('FortuneWire.send('.allMatches(stage).length, 1, reason: 'стол говорит только через reply, под своим номером');
    final made = cut(stage, 'private fun create(', 'spare = null');
    expect(made.indexOf('destroy(false)'), inInclusiveRange(0, made.indexOf('turn = number')),
        reason: 'прежний прощается под своим номером');
  });

  test('страница из окна приложения во второе окно не ставится', () {
    final stage = read('FortuneStage.kt');
    final attached = cut(stage, 'fun attached(', 'fun detached(');
    expect(attached.indexOf('if (pane != null) return a.finish()'), inInclusiveRange(0, attached.indexOf('setContentView')));
    final open = cut(read('FortuneDoor.kt'), 'private fun open(', 'private fun report(');
    expect(open.indexOf('if (inside) return'), inInclusiveRange(0, open.indexOf('startActivity')));
  });

  test('сбой браузера без страницы процесс не закрывает', () {
    expect(cut(read('FortuneStage.kt'), 'private fun blank()', 'private fun create('), contains('onRenderProcessGone'));
  });
}
