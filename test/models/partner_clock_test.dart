import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/dict_strings.dart';
import 'package:love_app/models/partner_clock.dart';
import 'package:love_app/utils/pair_time.dart';

/// Время партнёра в шапке чата (TOG-48): пояс лежит в поле `data` записи
/// виджета, подпись видна только при разных поясах.
void main() {
  group('пояс в поле data', () {
    test('читается строкой ±HH:MM', () {
      expect(zoneFromData({'zone': '+05:00'}), '+05:00');
      expect(zoneFromData({'zone': '-03:30'}), '-03:30');
    });

    test('мусор и пустота — пояса нет', () {
      expect(zoneFromData(null), isNull);
      expect(zoneFromData({}), isNull);
      expect(zoneFromData({'zone': ''}), isNull);
      expect(zoneFromData({'zone': 'Europe/Kyiv'}), isNull);
      expect(zoneFromData({'zone': 180}), isNull);
    });

    test('запись пояса не трогает занятие и заметку', () {
      final data = withZone({'doing': {'id': 'sleep'}, 'note': 'привет'}, '+03:00');
      expect(data['doing'], {'id': 'sleep'});
      expect(data['note'], 'привет');
      expect(data['zone'], '+03:00');
    });

    test('имя пояса ложится рядом, по нему сервер шлёт напоминания дат', () {
      final data = withZone({'note': 'привет'}, '+02:00', name: 'Europe/Kyiv');
      expect(data['zone'], '+02:00');
      expect(data[kZoneNameKey], 'Europe/Kyiv');
      expect(zoneNameFromData(data), 'Europe/Kyiv');
      expect(withZone({}, '+02:00').containsKey(kZoneNameKey), isFalse);
      expect(zoneNameFromData({'tzn': ''}), isNull);
      expect(zoneNameFromData({'tzn': 5}), isNull);
    });
  });

  group('часы партнёра', () {
    final now = DateTime.now();
    final mine = PairTime.zoneOf(now.timeZoneOffset);

    test('в одном поясе подписи нет', () {
      expect(partnerClock(mine, now: now), isNull);
    });

    test('без пояса подписи нет', () {
      expect(partnerClock(null, now: now), isNull);
    });

    test('в другом поясе — его часы', () {
      final other = now.timeZoneOffset + const Duration(hours: 5);
      final there = now.toUtc().add(other);
      final want = '${there.hour.toString().padLeft(2, '0')}:${there.minute.toString().padLeft(2, '0')}';
      expect(partnerClock(PairTime.zoneOf(other), now: now), want);
    });

    test('полчаса разницы тоже считаются', () {
      final other = now.timeZoneOffset + const Duration(minutes: 30);
      expect(partnerClock(PairTime.zoneOf(other), now: now), isNotNull);
    });
  });

  test('подпись по роду, и у каждой строки есть все языки', () {
    expect(partnerClockKey('female'), 'chatPartnerClockF');
    expect(partnerClockKey('male'), 'chatPartnerClockM');
    expect(partnerClockKey(''), 'chatPartnerClockX');
    for (final key in ['chatPartnerClockF', 'chatPartnerClockM', 'chatPartnerClockX']) {
      for (final lang in ['ru', 'en', 'de', 'fr', 'es', 'it', 'pt', 'uk', 'zh']) {
        expect(kStrings[key]?[lang], contains('{t}'), reason: '$key/$lang');
      }
    }
  });

  // Письмо 16.12.2026: «20:36 · у неё 21:38» — голое время визита читалось
  // как часы, а часы партнёра отставали на минуту.
  group('когда был в сети', () {
    String tr(String key) => kStrings[key]!['ru']!;
    final now = DateTime(2026, 12, 16, 20, 39);

    test('сегодня — «был в 20:36» по роду', () {
      final seen = DateTime(2026, 12, 16, 20, 36).millisecondsSinceEpoch;
      expect(partnerSeenLabel(seen, 'male', now: now, tr: tr), 'был в 20:36');
      expect(partnerSeenLabel(seen, 'female', now: now, tr: tr), 'была в 20:36');
      expect(partnerSeenLabel(seen, '', now: now, tr: tr), 'был(а) в 20:36');
    });

    test('вчера и раньше', () {
      final yday = DateTime(2026, 12, 15, 22, 10).millisecondsSinceEpoch;
      expect(partnerSeenLabel(yday, 'female', now: now, tr: tr), 'была вчера в 22:10');
      final old = DateTime(2026, 12, 2, 9, 0).millisecondsSinceEpoch;
      expect(partnerSeenLabel(old, 'male', now: now, tr: tr), 'был 02.12');
    });

    test('нет отметки — пусто', () {
      expect(partnerSeenLabel(null, 'male', now: now, tr: tr), '');
      expect(partnerSeenLabel(0, 'male', now: now, tr: tr), '');
    });

    test('у всех строк есть все языки', () {
      for (final k in ['At', 'Yday', 'On']) {
        for (final g in ['F', 'M', 'X']) {
          for (final lang in ['ru', 'en', 'de', 'fr', 'es', 'it', 'pt', 'uk', 'zh']) {
            expect(kStrings['chatSeen$k$g']?[lang], contains(k == 'On' ? '{d}' : '{t}'), reason: 'chatSeen$k$g/$lang');
          }
        }
      }
    });
  });

  test('часы перерисовываются на смене минуты', () {
    expect(untilNextMinute(DateTime(2026, 12, 16, 20, 39, 50, 0)).inMilliseconds, 10030);
    expect(untilNextMinute(DateTime(2026, 12, 16, 20, 39, 0, 0)).inMilliseconds, 60030);
  });
}
