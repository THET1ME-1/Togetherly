import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/pair_date.dart';
import 'package:love_app/services/pair_dates_service.dart';

/// Годовщина в «Наших датах» — от того же начала, что «Дней вместе» в профиле
/// и на главной (01.12.2026, «почему разное количество дней показывает»):
/// таймер стоял на 02.07.2026, пара сошлась в приложении 16.08.2026, профиль
/// писал «213 до годовщины», а карточка ближайшей даты — «258 дней, 1 год
/// вместе, 16 августа».
void main() {
  PairDate? anniversary(List<PairDate> all) {
    for (final d in all) {
      if (d.autoKind == AutoDateKind.anniversary) return d;
    }
    return null;
  }

  List<PairDate> build({DateTime? timer, DateTime? group, DateTime? anni}) => pairDatesFor(
        own: const [],
        isPaired: true,
        timerStart: timer,
        groupStart: group,
        anniversary: anni,
        birthdays: const {},
        myUid: 'me',
        names: const {},
      );

  test('правленый таймер: годовщина от даты таймера, а не от коннекта', () {
    final a = anniversary(build(timer: DateTime(2026, 7, 2, 22, 25), group: DateTime(2026, 8, 16, 13)));
    expect(a?.day, DateTime(2026, 7, 2));
  });

  test('таймер нетронут (день коннекта): годовщина из профиля, если раньше', () {
    final a = anniversary(build(timer: DateTime(2026, 8, 16, 9), group: DateTime(2026, 8, 16, 13), anni: DateTime(2025, 3, 8)));
    expect(a?.day, DateTime(2025, 3, 8));
  });

  test('таймеры ещё не загрузились: как прежде, от коннекта', () {
    final a = anniversary(build(group: DateTime(2026, 8, 16, 13)));
    expect(a?.day, DateTime(2026, 8, 16));
  });

  test('без пары дат нет', () {
    expect(
      pairDatesFor(
        own: const [], isPaired: false, timerStart: DateTime(2026, 7, 2), groupStart: DateTime(2026, 8, 16),
        anniversary: null, birthdays: const {}, myUid: 'me', names: const {}),
      isEmpty,
    );
  });
}
