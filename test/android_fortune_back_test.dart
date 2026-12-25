import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // 25.12.2026: окно гадания заводится вместе с приложением и подписывалось на
  // «Назад» само. Android 16+ отдаёт жест вложенному окну с такой подпиской
  // раньше, чем приложению, даже когда оно спрятано: жест «Назад» пропал на
  // всех экранах. Приложение закрывает и стол, и сундук само (PopScope).
  test('окно гадания не подписывается на жест «Назад»', () {
    final dir = Directory('android/app/src/main/kotlin/com/togetherly/love/fortune');
    for (final f in dir.listSync().whereType<File>()) {
      expect(f.readAsStringSync(), isNot(contains('registerOnBackInvokedCallback')), reason: f.path);
    }
  });
}
