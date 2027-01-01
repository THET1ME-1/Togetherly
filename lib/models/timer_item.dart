import 'dart:convert';

import 'counter_pause.dart';

/// Число дней таймера — одно на карточку, главную и предпросмотр редактора.
///
/// Счёт вперёд — КАЛЕНДАРНЫЕ дни (без времени суток), чтобы совпадать с
/// круговым экраном-лепестком и не «терять» день, пока текущее время не
/// дотянуло до времени старта. Деление часов на 24 с округлением страхует от
/// перехода на летнее время. Редактор считал полными сутками и ночью писал на
/// день меньше профиля (01.12.2026: 151 против 152).
///
/// Обратный отсчёт идёт СУТКАМИ: рядом с крупным числом тикают часы из
/// `timeElapsed`, и пока дни считались календарно, число менялось в полночь, а
/// часы — своим чередом (жалоба 28.08.2026: «счётчик дней сменяется в 00:00,
/// а не когда заканчивается отсчёт часов»).
int timerShownDays(DateTime start, {required bool countdown, required DateTime now}) {
  if (countdown) return start.difference(now).inDays;
  final startDay = DateTime(start.year, start.month, start.day);
  final nowDay = DateTime(now.year, now.month, now.day);
  return (nowDay.difference(startDay).inHours / 24).round();
}

/// Модель одного таймера (счётчик дней/времени с определённой даты).
class TimerItem {
  final String id;
  String title;
  DateTime startDate;
  bool isDefault;
  String emoji;
  bool isSystem; // system timers can't be deleted or renamed
  bool
  isCountdown; // true = countdown timer (days left), false = count up (days elapsed)
  String? backgroundImagePath; // local path to background image (not synced)

  /// Паузы счёта отношений. Есть только у таймера «Дней вместе».
  CounterPauses pauses;

  TimerItem({
    required this.id,
    required this.title,
    required this.startDate,
    this.isDefault = false,
    this.emoji = '❤️',
    this.isSystem = false,
    this.isCountdown = false,
    this.backgroundImagePath,
    this.pauses = CounterPauses.none,
  });

  // ── Вычисляемые значения ──

  /// Паузы, которые действуют: у своих таймеров и обратного отсчёта их нет.
  CounterPauses get activePauses =>
      isSystem && !isCountdown ? pauses : CounterPauses.none;

  /// Откуда считает круг таймера и его виджет.
  ///
  /// У счёта отношений время суток почти всегда случайное — минута, когда
  /// человек завёл дату, — а «N дней вместе» везде меняется в полночь. Поэтому
  /// круг идёт от начала того дня: иначе в годовщину он до вечера показывал бы
  /// «11 месяцев 30 дней». В первый день — от настоящей минуты. У своих
  /// таймеров и обратного отсчёта время выбрано человеком и остаётся.
  DateTime dialStart(DateTime now) {
    if (!isSystem || isCountdown) return startDate;
    final day = DateTime(startDate.year, startDate.month, startDate.day);
    return day == DateTime(now.year, now.month, now.day) ? startDate : day;
  }

  int get daysElapsed {
    final now = DateTime.now();
    return timerShownDays(activePauses.countFrom(startDate, now), countdown: isCountdown, now: now);
  }

  int get monthsElapsed {
    final now = DateTime.now();
    final startDate = activePauses.countFrom(this.startDate, now);
    if (isCountdown) {
      // Countdown: months until target date
      int months =
          (startDate.year - now.year) * 12 + startDate.month - now.month;
      if (startDate.day < now.day) months--;
      return months;
    } else {
      // Count up: months since start date
      int months =
          (now.year - startDate.year) * 12 + now.month - startDate.month;
      if (now.day < startDate.day) months--;
      return months;
    }
  }

  Duration get timeElapsed {
    if (isCountdown) {
      return startDate.difference(DateTime.now());
    } else {
      final now = DateTime.now();
      return (activePauses.frozenAt(startDate, now) ?? now)
          .difference(activePauses.countStart(startDate));
    }
  }

  String get formattedTime {
    final diff = timeElapsed;
    final d = diff.inDays.abs();
    final h = (diff.inHours.abs() % 24).toString().padLeft(2, '0');
    final m = (diff.inMinutes.abs() % 60).toString().padLeft(2, '0');
    final s = (diff.inSeconds.abs() % 60).toString().padLeft(2, '0');
    return '$d:$h:$m:$s';
  }

  String get formattedStartDate {
    final d = startDate.day.toString().padLeft(2, '0');
    final m = startDate.month.toString().padLeft(2, '0');
    final y = startDate.year.toString();
    final h = startDate.hour;
    final min = startDate.minute;
    if (h == 0 && min == 0) return '$d.$m.$y';
    return '$d.$m.$y  ${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
  }

  // ── Сериализация ──

  /// Таймер со временем суток: это момент, а не календарный день.
  ///
  /// TOG-56: дата уходила часами автора без пояса, и партнёр читал те же цифры
  /// своими часами — отсчёт до встречи в 19:00 по Киеву в Торонто шёл на семь
  /// часов дольше. Момент едет отдельным полем `startAt` в UTC, а `startDate`
  /// остаётся часами автора: его читают сборки, выпущенные до правки. Дата без
  /// времени (годовщина, день рождения) остаётся днём, у обоих те же цифры.
  bool get _hasTimeOfDay {
    final local = startDate.toLocal();
    return local.hour != 0 || local.minute != 0 || local.second != 0 || local.millisecond != 0;
  }

  static DateTime _readStart(Map<String, dynamic> json) {
    final at = DateTime.tryParse((json['startAt'] ?? '').toString());
    if (at != null) return at.toLocal();
    return DateTime.parse(json['startDate'] as String).toLocal();
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'startDate': startDate.toLocal().toIso8601String(),
    if (_hasTimeOfDay) 'startAt': startDate.toUtc().toIso8601String(),
    'isDefault': isDefault,
    'emoji': emoji,
    'isSystem': isSystem,
    'isCountdown': isCountdown,
    if (backgroundImagePath != null) 'backgroundImagePath': backgroundImagePath,
    // Пустым тоже: нет поля — пишет сборка до пауз, и сервер возвращает
    // прежние (hotpath, `timer_pauses.py`), иначе она стёрла бы паузу.
    if (isSystem) 'pauses': pauses.toJson(),
  };

  factory TimerItem.fromJson(Map<String, dynamic> json) => TimerItem(
    id: json['id'] as String,
    title: json['title'] as String,
    startDate: _readStart(json),
    isDefault: json['isDefault'] as bool? ?? false,
    emoji: json['emoji'] as String? ?? '❤️',
    isSystem: json['isSystem'] as bool? ?? false,
    isCountdown: json['isCountdown'] as bool? ?? false,
    backgroundImagePath: json['backgroundImagePath'] as String?,
    pauses: CounterPauses.fromJson(json['pauses']),
  );

  static String encodeList(List<TimerItem> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  static List<TimerItem> decodeList(String source) {
    final list = jsonDecode(source) as List;
    return list
        .map((e) => TimerItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  TimerItem copyWith({
    String? id,
    String? title,
    DateTime? startDate,
    bool? isDefault,
    String? emoji,
    bool? isSystem,
    bool? isCountdown,
    String? backgroundImagePath,
    CounterPauses? pauses,
  }) => TimerItem(
    id: id ?? this.id,
    title: title ?? this.title,
    startDate: startDate ?? this.startDate,
    isDefault: isDefault ?? this.isDefault,
    emoji: emoji ?? this.emoji,
    isSystem: isSystem ?? this.isSystem,
    isCountdown: isCountdown ?? this.isCountdown,
    backgroundImagePath: backgroundImagePath ?? this.backgroundImagePath,
    pauses: pauses ?? this.pauses,
  );
}
