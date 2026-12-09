import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// В расширениях iPhone нет `#available` на версию не выше минимальной.
///
/// Такая проверка всегда истинна, и ветку `else` компилятор не проверяет на
/// доступность. Xcode 27 подставлял туда `TupleContent` (тип есть только с
/// iOS 26), и на iOS 17–18 расширение виджетов падало на списке виджетов:
/// из галереи пропадали все виджеты (1.46 (279), 08.12.2026). Нужна новая
/// ветка — пиши её без проверки; старые iOS сюда не попадут.
void main() {
  final project = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();

  // Минимальная iOS расширения — из его цели в проекте (по INFOPLIST_FILE).
  double minimumFor(String folder) {
    final blocks = RegExp(r'buildSettings = \{(.*?)\};', dotAll: true)
        .allMatches(project)
        .map((m) => m.group(1)!)
        .where((b) => b.contains('INFOPLIST_FILE = $folder/'));
    final versions = blocks
        .map((b) => RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+);').firstMatch(b))
        .whereType<RegExpMatch>()
        .map((m) => double.parse(m.group(1)!))
        .toSet();
    expect(versions, hasLength(1), reason: '$folder: одна минимальная iOS на все сборки');
    return versions.single;
  }

  for (final folder in [
    'TogetherlyWidget',
    'TogetherlyNotificationService',
    'TogetherlyNotificationContent',
  ]) {
    test('$folder: нет всегда истинных #available', () {
      final minimum = minimumFor(folder);
      final dead = <String>[];
      for (final f in Directory('ios/$folder').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.swift')) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          for (final m in RegExp(r'#(?:un)?available\(iOS ([0-9.]+)').allMatches(lines[i])) {
            if (double.parse(m.group(1)!) <= minimum) {
              dead.add('${f.path}:${i + 1}: ${lines[i].trim()}');
            }
          }
        }
      }
      expect(dead, isEmpty, reason: 'минимальная iOS $minimum');
    });
  }

  test('расширения: ForEach не по диапазону', () {
    // Любой `ForEach` по `Range<Int>` — и `ForEach(0..<n)`, и с `id: \.self` —
    // Xcode 27 собирает через ForEach.create, которой нет до iOS 26: на iOS
    // 17–18 виджет с ним падает. Правка f0fce14a убрала только `id:`, и
    // create остался в бинаре (сборка 09.12.2026). Перебирать — массивом:
    // `ForEach(Array(0..<n), id: \.self)`.
    final bad = <String>[];
    for (final folder in [
      'TogetherlyWidget',
      'TogetherlyNotificationService',
      'TogetherlyNotificationContent',
    ]) {
      for (final f in Directory('ios/$folder').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.swift')) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (RegExp(r'ForEach\(\s*\(?[\w.]+\s*\.\.[.<]').hasMatch(lines[i])) {
            bad.add('${f.path}:${i + 1}: ${lines[i].trim()}');
          }
        }
      }
    }
    expect(bad, isEmpty);
  });
}
