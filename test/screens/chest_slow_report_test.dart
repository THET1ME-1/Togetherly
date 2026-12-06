import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// «Сундук открывался долго» меряется от закрытия рекламы, а не от нажатия.
///
/// До 20.10.2026 секундомер шёл с нажатия, и в отчёт попадал сам ролик
/// (30–90 секунд): почти каждое открытие за рекламу уходило в Bugsink как
/// `chest: не открылся — slow`, 52 тысячи событий. Они вытесняли из хранилища
/// настоящие ошибки, и отчёты с 1.37.1 пропали через несколько часов.
void main() {
  test('после рекламы секундомер открытия начинается заново', () {
    final source = File('lib/screens/chest_screen.dart').readAsStringSync();
    final adEnd = source.indexOf('adShown = true;');
    final slowCheck = source.indexOf("'slow'");
    expect(adEnd, greaterThan(0));
    expect(slowCheck, greaterThan(adEnd));
    final between = source.substring(adEnd, slowCheck);
    expect(between, contains('total.reset()'), reason: 'время ролика не должно попадать в «долго»');
  });

  // Обращение 714 (06.12.2026): анимации выключены, а сундук всё равно ждал
  // файл открытия (до 8 с на слабой сети), хотя показывать его не будет.
  test('без анимаций открытие не ждёт файл анимации', () {
    final source = File('lib/screens/chest_screen.dart').readAsStringSync();
    final wait = source.indexOf('await ChestFrames.prefetch(slot.openUrl)');
    expect(wait, greaterThan(0));
    final line = source.substring(source.lastIndexOf('\n', wait), wait);
    expect(line, contains('if (!still)'), reason: 'ожидание анимации только когда она будет играть');
    expect(source.substring(0, wait), contains('maybeDisableAnimationsOf(context)'));
  });
}
