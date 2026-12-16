import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/ailment.dart';
import 'package:love_app/models/connection.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Несколько состояний самочувствия (16.12.2026): порядок, запись для сервера
/// и чтение записей прежних сборок.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLanguage(AppLanguage.ru);
  });

  test('порядок: сперва тяжёлые, внутри уровня — как в каталоге', () {
    final ids = orderAilments(['fatigue', 'throat', 'fever', 'headache', 'nope']).map((a) => a.id);
    expect(ids, ['fever', 'headache', 'throat', 'fatigue']);
  });

  test('запись держит прежние поля для выпущенных сборок и весь набор в items', () {
    final now = DateTime.utc(2026, 12, 16, 9);
    final rec = ailmentRecord(orderAilments(['headache', 'fever']), now);
    expect(rec['id'], 'fever');
    expect(rec['emoji'], ailmentById('fever')!.emoji);
    expect(rec['label'], 'Температура, Голова болит');
    expect(rec['updatedAt'], '2026-12-16T09:00:00.000Z');
    expect((rec['items'] as List).map((e) => (e as Map)['id']), ['fever', 'headache']);
  });

  test('запись новой сборки читается целиком', () {
    final now = DateTime.now();
    final a = MemberAilment.fromJson({
      ...ailmentRecord(orderAilments(['cold', 'cough']), now),
      'updatedAt': now,
    });
    expect(a.isNotEmpty, isTrue);
    expect(a.entries.map((e) => e.id), ['cold', 'cough']);
  });

  test('запись прежней сборки — одно состояние', () {
    final a = MemberAilment.fromJson({
      'id': 'fatigue',
      'label': 'Усталость',
      'emoji': '😴',
      'updatedAt': DateTime.now(),
    });
    expect(a.entries.map((e) => e.id), ['fatigue']);
  });

  test('время уходит в UTC и читается тем же мгновением в любом поясе', () {
    // Отметка партнёра в UTC+5 в 14:00 по его часам = 09:00 UTC.
    final local = DateTime.utc(2026, 12, 16, 9);
    final rec = ailmentRecord(orderAilments(['cold']), local);
    final read = DateTime.tryParse(rec['updatedAt'] as String)!;
    expect(read.isUtc, isTrue);
    // Смотрящий через два часа после отметки видит «2 ч», где бы он ни был.
    expect(DateTime.utc(2026, 12, 16, 11).difference(read), const Duration(hours: 2));
  });

  test('время строкой тоже читается', () {
    final a = MemberAilment.fromJson({
      'id': 'fatigue',
      'updatedAt': DateTime.now().toIso8601String(),
    });
    expect(a.isNotEmpty, isTrue);
  });

  test('незнакомое сборке состояние показывает подпись из записи', () {
    final a = MemberAilment.fromJson({
      'id': 'fever',
      'updatedAt': DateTime.now(),
      'items': [
        {'id': 'fever', 'label': 'Температура', 'emoji': '🌡️'},
        {'id': 'migraine_x', 'label': 'Мигрень', 'emoji': '🤯'},
      ],
    });
    expect(a.entries.map((e) => e.shownLabel), ['Температура', 'Мигрень']);
    expect(ailmentsLine(a.entries), 'Температура, Мигрень');
  });

  test('заголовок плашки — по полу, без пола — «приболел(а)»', () {
    expect(ailmentBannerTitle('Аня', 'female'), 'Аня приболела');
    expect(ailmentBannerTitle('Саша', 'мужской'), 'Саша приболел');
    expect(ailmentBannerTitle('Кай', ''), 'Кай приболел(а)');
    expect(ailmentBannerTitle('Кай', 'кошкодевочка'), 'Кай приболел(а)');
  });

  test('«Я здорова» / «Я здоров» по своему полу', () {
    expect(ailmentHealthyLabel('female'), 'Я здорова');
    expect(ailmentHealthyLabel('male'), 'Я здоров');
    expect(ailmentHealthyLabel(''), 'Я здоров(а)');
  });
}
