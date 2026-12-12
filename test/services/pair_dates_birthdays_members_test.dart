import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/pair_date.dart';
import 'package:love_app/services/pair_dates_service.dart';

/// Обращение 749, 12.12.2026: «отвязал пару с бывшей, а с нынешней девушкой
/// показывается дата рождения бывшей». Пустую карту дней рождения новой пары
/// приложение не применяет и держит прежнюю, поэтому даты берут дни рождения
/// только тех, кто сейчас в паре.
void main() {
  List<String> birthdayOwners(Map<String, DateTime> birthdays) => pairDatesFor(
        own: const [],
        isPaired: true,
        timerStart: null,
        groupStart: DateTime(2026, 12, 10),
        anniversary: null,
        birthdays: birthdays,
        myUid: 'me',
        names: const {'girl': 'Кристина'},
      ).where((d) => d.autoKind == AutoDateKind.birthday).map((d) => d.subjectUid!).toList();

  test('день рождения человека не из пары не показывается', () {
    expect(birthdayOwners({'me': DateTime(2008, 3, 23), 'ex': DateTime(2009, 2, 18)}), ['me']);
  });

  test('свой и партнёра показываются', () {
    expect(birthdayOwners({'me': DateTime(2008, 3, 23), 'girl': DateTime(2008, 5, 1)})..sort(), ['girl', 'me']);
  });
}
