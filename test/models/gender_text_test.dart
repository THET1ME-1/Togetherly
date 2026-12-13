import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/gender_text.dart';
import 'package:love_app/models/user_data.dart';

// Письмо Ильи (13.12.2026): вписал «Мужской» в «Свой пол», а приложение
// писало о нём в женском роде — после входа всё, кроме `male`, становилось
// женским.
void main() {
  group('plainGender', () {
    test('однозначные слова сводятся к male и female', () {
      expect(plainGender('Мужской'), 'male');
      expect(plainGender(' парень '), 'male');
      expect(plainGender('ЧОЛОВІК'), 'male');
      expect(plainGender('Женский'), 'female');
      expect(plainGender('девушка'), 'female');
      expect(plainGender('male'), 'male');
      expect(plainGender('female'), 'female');
    });

    test('свой пол остаётся как написан', () {
      expect(plainGender('кошкодевочка'), 'кошкодевочка');
      expect(plainGender('Небинар'), 'Небинар');
      expect(plainGender('unspecified'), 'unspecified');
      expect(plainGender(null), '');
      expect(plainGender('  '), '');
    });
  });

  group('genderFromStorage', () {
    test('слово из «Своего пола» — обычный пол', () {
      final g = UserData.genderFromStorage('Мужской')!;
      expect(g.gender, Gender.male);
      expect(g.custom, isNull);
    });

    test('«Не хочу указывать» и свой пол не превращаются в женский', () {
      final none = UserData.genderFromStorage('unspecified')!;
      expect(none.gender, Gender.unspecified);
      expect(none.custom, isNull);
      final own = UserData.genderFromStorage('ламинат')!;
      expect(own.gender, Gender.unspecified);
      expect(own.custom, 'ламинат');
    });

    test('пусто — пол не известен', () {
      expect(UserData.genderFromStorage(''), isNull);
      expect(UserData.genderFromStorage(null), isNull);
    });
  });

  test('экраны входа берут пол только через genderFromStorage', () {
    for (final path in [
      'lib/main.dart',
      'lib/screens/login_screen.dart',
      'lib/screens/setup_screen.dart',
    ]) {
      final src = File(path).readAsStringSync();
      expect(src.contains("== 'male' ? Gender.male : Gender.female"), isFalse,
          reason: '$path снова делает из любого пола женский');
    }
  });

  test('слова те же, что на сервере', () {
    final dart = File('lib/models/gender_text.dart').readAsStringSync();
    final py = File('pocketbase/hotpath/hotpath.py').readAsStringSync();
    Set<String> words(String src, String name) {
      final start = src.indexOf(name);
      expect(start, greaterThan(-1), reason: name);
      final body = src.substring(start, src.indexOf('}', start));
      return RegExp('["\']([^"\']+)["\']')
          .allMatches(body)
          .map((m) => m.group(1)!)
          .toSet();
    }

    expect(words(py, '_МУЖСКИЕ_СЛОВА = {'), words(dart, '_maleWords = {'));
    expect(words(py, '_ЖЕНСКИЕ_СЛОВА = {'), words(dart, '_femaleWords = {'));
  });
}
