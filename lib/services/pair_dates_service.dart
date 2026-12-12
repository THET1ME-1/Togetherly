import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/pair_data.dart';
import '../models/pair_date.dart';
import '../utils/couple_days.dart';
import 'pair_date_repository.dart';
import 'phone_calendar_sync.dart';
import 'timer_service.dart';

/// Даты активной пары для экранов (TOG-61): календарь настроений, лист дня,
/// «Все даты». Подписка одна на приложение — её ставит главная при смене пары,
/// и с ней же календарь телефона узнаёт о правках.
class PairDatesService extends ChangeNotifier {
  PairDatesService._();
  static final PairDatesService instance = PairDatesService._();

  String _groupId = '';
  StreamSubscription<List<PairDate>>? _sub;
  List<PairDate> _own = const [];

  String get groupId => _groupId;

  /// Свои даты пары, без готовых.
  List<PairDate> get own => _own;

  /// Подписаться на даты пары [groupId]; пусто — пары нет, дат нет.
  void bind(String groupId) {
    if (groupId == _groupId) return;
    _sub?.cancel();
    _sub = null;
    _own = const [];
    _groupId = groupId;
    notifyListeners();
    if (groupId.isEmpty) return;
    _sub = PairDateRepository.instance.watch(groupId).listen((dates) {
      _own = dates;
      notifyListeners();
      PhoneCalendarSync.instance.mirror(dates);
    });
  }

  /// Таймеры пары: от системного считается годовщина, как «Дней вместе» в
  /// профиле и на главной. Ставит главная вместе с [bind].
  TimerService? _timers;
  void bindTimers(TimerService timers) {
    if (identical(timers, _timers)) return;
    _timers?.removeListener(notifyListeners);
    _timers = timers;
    timers.addListener(notifyListeners);
    notifyListeners();
  }

  /// Свои даты и готовые: годовщина пары и дни рождения обоих. Без пары —
  /// ничего: даты одиночки застряли бы в одиночной группе (урок TOG-84).
  List<PairDate> allFor(PairData pair, {required String myUid}) => pairDatesFor(
        own: _own,
        isPaired: pair.isPaired,
        timerStart: _timers?.systemTimer?.startDate,
        groupStart: pair.startDate,
        anniversary: pair.anniversaryDate,
        birthdays: pair.manager.activeConnection?.memberBirthdays ?? const <String, DateTime>{},
        myUid: myUid,
        names: {for (final p in pair.partners) p.uid: p.name},
      );
}

/// Даты пары для экранов. Годовщина считается от начала отношений по общему
/// правилу [coupleStartDate], тем же, что «Дней вместе» в профиле и на главной.
/// Прежде она шла от дня коннекта, и при таймере на 02.07 и коннекте 16.08
/// профиль писал «213 до годовщины», а ближайшая дата — «258 дней» и 16 августа
/// (01.12.2026, «почему разное количество дней показывает»).
@visibleForTesting
List<PairDate> pairDatesFor({
  required List<PairDate> own,
  required bool isPaired,
  required DateTime? timerStart,
  required DateTime? groupStart,
  required DateTime? anniversary,
  required Map<String, DateTime> birthdays,
  required String myUid,
  required Map<String, String> names,
}) {
  if (!isPaired) return const [];
  final start = coupleStartDate(timerStart: timerStart, groupStart: groupStart, anniversary: anniversary);
  // Только участники этой пары: карта дней рождения переживает смену пары
  // (пустую карту новой пары приложение не применяет), и после расставания
  // в датах стоял день рождения бывшей (обращение 749, 12.12.2026).
  final members = {
    for (final e in birthdays.entries)
      if (e.key == myUid || names.containsKey(e.key)) e.key: e.value,
  };
  return [
    ...own,
    ...autoDates(start: start, birthdays: members, myUid: myUid, names: names),
  ];
}
