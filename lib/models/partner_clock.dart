import '../services/app_zone.dart';
import '../utils/pair_time.dart';

/// Время партнёра (TOG-48, 14.11.2026).
///
/// Отзыв в Google Play: «чтобы можно было отслеживать часовой пояс / реальное
/// время партнёра». Пояс каждый телефон кладёт в своё поле `data` записи
/// `widget_data` ключом `zone` (строка `±HH:MM`, как `tz` у настроений): схему
/// сервера менять не нужно, правка записи и так доходит до партнёра.

/// Ключ пояса в поле `data`.
const String kZoneKey = 'zone';

/// Пояс из поля `data` записи виджета. Пусто и мусор — null.
String? zoneFromData(dynamic data) {
  if (data is! Map) return null;
  final raw = data[kZoneKey];
  if (raw is! String) return null;
  return PairTime.zoneToDuration(raw) == null ? null : raw;
}

/// Ключ имени пояса (`Europe/Kyiv`) в поле `data`. Смещения хватает часам
/// партнёра, а серверу, который шлёт напоминания «Наших дат» в 9:00 по часам
/// человека (TOG-61), нужно имя: по нему он знает переводы часов.
const String kZoneNameKey = 'tzn';

/// Имя пояса из поля `data` записи виджета. Пусто и мусор — null.
String? zoneNameFromData(dynamic data) {
  if (data is! Map) return null;
  final raw = data[kZoneNameKey];
  return raw is String && raw.isNotEmpty ? raw : null;
}

/// Поле `data` с новым поясом и, если телефон его назвал, именем пояса.
/// Остальные ключи (занятие, заметка, цвет) на месте: сервер перезаписывает
/// json целиком.
Map<String, dynamic> withZone(Map<dynamic, dynamic> data, String zone, {String? name}) => {
      for (final e in data.entries) e.key.toString(): e.value,
      kZoneKey: zone,
      if (name != null && name.isNotEmpty) kZoneNameKey: name,
    };

/// Сколько ждать до начала следующей минуты (с запасом в 30 мс, чтобы
/// таймер не сработал на последней миллисекунде прежней).
Duration untilNextMinute(DateTime now) =>
    Duration(milliseconds: 60000 - (now.second * 1000 + now.millisecond) + 30);

/// Подпись «была в 20:36» в шапке чата (16.12.2026). Голое «20:36» рядом с
/// «у неё 21:38» читалось как часы, а не как время визита. Сегодня — время,
/// вчера — «вчера в 22:10», раньше — дата. Пусто, если отметки нет.
String partnerSeenLabel(int? seenAtMs, String gender, {DateTime? now, required String Function(String key) tr}) {
  if (seenAtMs == null || seenAtMs <= 0) return '';
  final seen = DateTime.fromMillisecondsSinceEpoch(seenAtMs);
  final n = now ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final hhmm = '${two(seen.hour)}:${two(seen.minute)}';
  final g = switch (gender) { 'female' => 'F', 'male' => 'M', _ => 'X' };
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(seen.year, seen.month, seen.day);
  if (day == today) return tr('chatSeenAt$g').replaceAll('{t}', hhmm);
  if (day == DateTime(today.year, today.month, today.day - 1)) {
    return tr('chatSeenYday$g').replaceAll('{t}', hhmm);
  }
  return tr('chatSeenOn$g').replaceAll('{d}', '${two(seen.day)}.${two(seen.month)}');
}

/// Ключ подписи «у неё 02:14» по роду партнёра.
String partnerClockKey(String gender) => switch (gender) {
      'female' => 'chatPartnerClockF',
      'male' => 'chatPartnerClockM',
      _ => 'chatPartnerClockX',
    };

/// Часы партнёра `HH:MM`, если его пояс отличается от моего. В одном поясе
/// подпись не нужна: время у обоих одно и то же.
String? partnerClock(String? partnerZone, {DateTime? now}) {
  final offset = PairTime.zoneToDuration(partnerZone);
  if (offset == null) return null;
  final moment = now ?? DateTime.now();
  if (offset == AppZone.instance.offsetAt(moment)) return null;
  final there = moment.toUtc().add(offset);
  return '${there.hour.toString().padLeft(2, '0')}:${there.minute.toString().padLeft(2, '0')}';
}
