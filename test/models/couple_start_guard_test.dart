import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/couple_start.dart';
import 'package:love_app/models/timer_item.dart';

/// День коннекта (`pair.startDate`) — не начало отношений. Каждый экран,
/// бравший его сам, показывал «сегодняшнюю» годовщину или «3 дня вместе» при
/// годах отношений: 24.08, 01.09, 22.10, 01.12 и 03.12.2026 одно и то же в
/// разных местах. Здесь правило и сторож по исходникам.
void main() {
  final now = DateTime(2026, 12, 3, 20);
  final connect = DateTime(2026, 12, 3, 10);

  TimerItem timer(DateTime start, {bool system = false, bool countdown = false}) =>
      TimerItem(id: 't', title: 't', startDate: start, isSystem: system, isCountdown: countdown);

  group('counterStart', () {
    test('нетронутый таймер «Дней вместе» и годовщина — от годовщины, не от коннекта', () {
      final c = counterStart(
        chosen: timer(connect, system: true),
        systemTimer: timer(connect, system: true),
        groupStart: connect,
        anniversary: DateTime(2025, 6, 1),
        now: now,
      );
      expect(c.start, DateTime(2025, 6, 1));
      expect(c.days, 550);
    });

    test('правленый таймер «Дней вместе» — его дата', () {
      final c = counterStart(
        chosen: timer(DateTime(2024, 2, 14), system: true),
        systemTimer: timer(DateTime(2024, 2, 14), system: true),
        groupStart: connect,
        anniversary: DateTime(2025, 6, 1),
        now: now,
      );
      expect(c.start, DateTime(2024, 2, 14));
    });

    test('свой таймер человека — как есть', () {
      final c = counterStart(
        chosen: timer(DateTime(2026, 12, 31), countdown: true),
        systemTimer: timer(connect, system: true),
        groupStart: connect,
        now: now,
      );
      expect(c.start, DateTime(2026, 12, 31));
      expect(c.days, 27);
    });

    test('таймеры не загрузились — годовщина, а не коннект', () {
      final c = counterStart(groupStart: connect, anniversary: DateTime(2025, 6, 1), now: now);
      expect(c.start, DateTime(2025, 6, 1));
    });
  });

  test('день коннекта берётся только через общее правило', () {
    // Дата пары или связи разрешена аргументом groupStart: (его разбирает
    // coupleStartDate) и в этих местах — не как начало отношений.
    const allowed = <String>{
      // Модели и само правило.
      'lib/models/connection.dart',
      'lib/models/pair_data.dart',
      'lib/models/couple_start.dart',
      'lib/models/connections_manager.dart',
    };
    const allowedLines = <String>[
      // Таймер «Дней вместе» создаётся с днём коннекта: так правило отличает
      // нетронутый таймер от правленого.
      'if (_pairData.startDate != null) {',
      'startDate: _pairData.startDate!,',
      // Передаётся дальше вместе с таймером и годовщиной, считает получатель
      // общим правилом (статистика пары, синк виджетов).
      'startDate: widget.pairData.startDate,',
      'activeStartDate: _pairData.startDate,',
    ];
    final use = RegExp(r'([Pp]air(Data)?|[Cc]onnection|conn)[!?]?\.startDate\b');
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') || allowed.contains(path)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.startsWith('//') || !use.hasMatch(line)) continue;
        if (line.contains('groupStart:')) continue;
        if (allowedLines.any(line.contains)) continue;
        bad.add('$path:${i + 1}: $line');
      }
    }
    expect(bad, isEmpty,
        reason: 'дату пары брать через pairStartOf / counterStart '
            '(lib/models/couple_start.dart), а не напрямую');
  });
}
