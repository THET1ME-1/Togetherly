import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../utils/pair_time.dart';

/// Часовой пояс, выбранный в настройках приложения (12.12.2026).
///
/// Владелец: «менять не в настройках телефона, а в настройках приложения».
/// Выбранный пояс — это «моё время» для пары: его видит партнёр (`zone` в
/// записи виджета), по нему считается моё время в «Нашем времени», по его
/// имени сервер шлёт напоминания «Наших дат» и вечернее напоминание.
///
/// Метки настроений и воспоминаний (`tz`) идут по-прежнему по телефону: их
/// «сегодня» — это день на экране телефона, и чужой пояс увёл бы отметку в
/// другие сутки.
///
/// Пусто — как на телефоне.
class AppZone {
  AppZone._();
  static final AppZone instance = AppZone._();

  static const String _key = 'app_time_zone';

  /// Имя выбранного пояса (`Europe/Moscow`) или null — как на телефоне.
  final ValueNotifier<String?> name = ValueNotifier<String?>(null);

  static bool _tzReady = false;
  static void _ensureTz() {
    if (_tzReady) return;
    tzdata.initializeTimeZones();
    _tzReady = true;
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final saved = p.getString(_key);
    name.value = saved != null && _known(saved) ? saved : null;
  }

  /// Выбрать пояс; null — вернуться к поясу телефона. Незнакомое имя не
  /// принимается.
  Future<void> set(String? zone) async {
    final p = await SharedPreferences.getInstance();
    if (zone == null || !_known(zone)) {
      await p.remove(_key);
      name.value = null;
      return;
    }
    await p.setString(_key, zone);
    name.value = zone;
  }

  static bool _known(String zone) {
    _ensureTz();
    return tz.timeZoneDatabase.locations.containsKey(zone);
  }

  /// Смещение пояса [zone] в момент [moment].
  static Duration offsetOf(String zone, DateTime moment) {
    _ensureTz();
    return tz.TZDateTime.from(moment, tz.getLocation(zone)).timeZoneOffset;
  }

  /// Моё смещение в момент [moment]: выбранный пояс или пояс телефона.
  Duration offsetAt(DateTime moment) {
    final zone = name.value;
    return zone == null ? moment.toLocal().timeZoneOffset : offsetOf(zone, moment);
  }

  /// Мой пояс строкой `±HH:MM` — для партнёра.
  String zoneNow([DateTime? now]) {
    final moment = now ?? DateTime.now();
    return name.value == null ? PairTime.zoneNow(moment) : PairTime.zoneOf(offsetAt(moment));
  }

  /// Части света, где живут люди; служебные `Etc/…` и старые синонимы
  /// (`US/…`, `Canada/…`) в список не идут.
  static const _regions = {
    'Africa', 'America', 'Antarctica', 'Asia', 'Atlantic', 'Australia', 'Europe', 'Indian', 'Pacific',
  };

  /// Все пояса для выбора.
  static List<String> zones() {
    _ensureTz();
    return [
      for (final z in tz.timeZoneDatabase.locations.keys)
        if (_regions.contains(z.split('/').first)) z,
    ]..sort();
  }

  /// Город пояса на языке [lang]: русское или украинское имя, где оно есть,
  /// иначе последняя часть имени (`New_York` → `New York`).
  static String cityName(String zone, String lang) {
    final own = _cities[zone];
    if (own != null && (lang == 'ru' || lang == 'uk')) return lang == 'uk' ? own.$2 : own.$1;
    return zone.split('/').last.replaceAll('_', ' ');
  }

  /// Поиск по городу (на языке и по-английски) и по имени пояса.
  static List<String> search(String query, String lang) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return zones();
    return [
      for (final z in zones())
        if (cityName(z, lang).toLowerCase().contains(q) ||
            cityName(z, 'en').toLowerCase().contains(q) ||
            (_cities[z]?.$1.toLowerCase().contains(q) ?? false) ||
            (_cities[z]?.$2.toLowerCase().contains(q) ?? false) ||
            z.toLowerCase().replaceAll('_', ' ').contains(q))
          z,
    ];
  }

  /// Русские и украинские имена городов, где живут люди приложения и их
  /// пары: Россия, Украина, Беларусь, Молдова, Казахстан и соседи, Европа,
  /// Америка, Азия. Остальные пояса подписаны по-английски.
  static const Map<String, (String, String)> _cities = {
    'Europe/Kaliningrad': ('Калининград', 'Калінінград'),
    'Europe/Moscow': ('Москва', 'Москва'),
    'Europe/Samara': ('Самара', 'Самара'),
    'Europe/Volgograd': ('Волгоград', 'Волгоград'),
    'Europe/Saratov': ('Саратов', 'Саратов'),
    'Europe/Ulyanovsk': ('Ульяновск', 'Ульяновськ'),
    'Europe/Astrakhan': ('Астрахань', 'Астрахань'),
    'Europe/Kirov': ('Киров', 'Кіров'),
    'Asia/Yekaterinburg': ('Екатеринбург', 'Єкатеринбург'),
    'Asia/Omsk': ('Омск', 'Омськ'),
    'Asia/Novosibirsk': ('Новосибирск', 'Новосибірськ'),
    'Asia/Barnaul': ('Барнаул', 'Барнаул'),
    'Asia/Tomsk': ('Томск', 'Томськ'),
    'Asia/Novokuznetsk': ('Новокузнецк', 'Новокузнецьк'),
    'Asia/Krasnoyarsk': ('Красноярск', 'Красноярськ'),
    'Asia/Irkutsk': ('Иркутск', 'Іркутськ'),
    'Asia/Chita': ('Чита', 'Чита'),
    'Asia/Yakutsk': ('Якутск', 'Якутськ'),
    'Asia/Vladivostok': ('Владивосток', 'Владивосток'),
    'Asia/Sakhalin': ('Южно-Сахалинск', 'Південно-Сахалінськ'),
    'Asia/Magadan': ('Магадан', 'Магадан'),
    'Asia/Kamchatka': ('Петропавловск-Камчатский', 'Петропавловськ-Камчатський'),
    'Asia/Anadyr': ('Анадырь', 'Анадир'),
    'Europe/Kyiv': ('Киев', 'Київ'),
    'Europe/Kiev': ('Киев', 'Київ'),
    'Europe/Simferopol': ('Симферополь', 'Сімферополь'),
    'Europe/Minsk': ('Минск', 'Мінськ'),
    'Europe/Chisinau': ('Кишинёв', 'Кишинів'),
    'Europe/Riga': ('Рига', 'Рига'),
    'Europe/Vilnius': ('Вильнюс', 'Вільнюс'),
    'Europe/Tallinn': ('Таллин', 'Таллінн'),
    'Europe/Warsaw': ('Варшава', 'Варшава'),
    'Europe/Prague': ('Прага', 'Прага'),
    'Europe/Berlin': ('Берлин', 'Берлін'),
    'Europe/Paris': ('Париж', 'Париж'),
    'Europe/London': ('Лондон', 'Лондон'),
    'Europe/Madrid': ('Мадрид', 'Мадрид'),
    'Europe/Rome': ('Рим', 'Рим'),
    'Europe/Vienna': ('Вена', 'Відень'),
    'Europe/Amsterdam': ('Амстердам', 'Амстердам'),
    'Europe/Brussels': ('Брюссель', 'Брюссель'),
    'Europe/Lisbon': ('Лиссабон', 'Лісабон'),
    'Europe/Helsinki': ('Хельсинки', 'Гельсінкі'),
    'Europe/Stockholm': ('Стокгольм', 'Стокгольм'),
    'Europe/Oslo': ('Осло', 'Осло'),
    'Europe/Copenhagen': ('Копенгаген', 'Копенгаген'),
    'Europe/Bucharest': ('Бухарест', 'Бухарест'),
    'Europe/Sofia': ('София', 'Софія'),
    'Europe/Athens': ('Афины', 'Афіни'),
    'Europe/Belgrade': ('Белград', 'Белград'),
    'Europe/Budapest': ('Будапешт', 'Будапешт'),
    'Europe/Istanbul': ('Стамбул', 'Стамбул'),
    'Europe/Zurich': ('Цюрих', 'Цюрих'),
    'Asia/Tbilisi': ('Тбилиси', 'Тбілісі'),
    'Asia/Yerevan': ('Ереван', 'Єреван'),
    'Asia/Baku': ('Баку', 'Баку'),
    'Asia/Almaty': ('Алматы', 'Алмати'),
    'Asia/Qostanay': ('Костанай', 'Костанай'),
    'Asia/Aqtobe': ('Актобе', 'Актобе'),
    'Asia/Aqtau': ('Актау', 'Актау'),
    'Asia/Atyrau': ('Атырау', 'Атирау'),
    'Asia/Oral': ('Уральск', 'Уральськ'),
    'Asia/Qyzylorda': ('Кызылорда', 'Кизилорда'),
    'Asia/Tashkent': ('Ташкент', 'Ташкент'),
    'Asia/Samarkand': ('Самарканд', 'Самарканд'),
    'Asia/Bishkek': ('Бишкек', 'Бішкек'),
    'Asia/Dushanbe': ('Душанбе', 'Душанбе'),
    'Asia/Ashgabat': ('Ашхабад', 'Ашгабат'),
    'Asia/Dubai': ('Дубай', 'Дубай'),
    'Asia/Jerusalem': ('Иерусалим', 'Єрусалим'),
    'Asia/Bangkok': ('Бангкок', 'Бангкок'),
    'Asia/Shanghai': ('Пекин, Шанхай', 'Пекін, Шанхай'),
    'Asia/Tokyo': ('Токио', 'Токіо'),
    'Asia/Seoul': ('Сеул', 'Сеул'),
    'Asia/Singapore': ('Сингапур', 'Сінгапур'),
    'Asia/Kolkata': ('Индия', 'Індія'),
    'Asia/Ho_Chi_Minh': ('Хошимин', 'Хошимін'),
    'Asia/Makassar': ('Бали', 'Балі'),
    'Africa/Cairo': ('Каир', 'Каїр'),
    'America/New_York': ('Нью-Йорк', 'Нью-Йорк'),
    'America/Chicago': ('Чикаго', 'Чикаго'),
    'America/Denver': ('Денвер', 'Денвер'),
    'America/Los_Angeles': ('Лос-Анджелес', 'Лос-Анджелес'),
    'America/Toronto': ('Торонто', 'Торонто'),
    'America/Vancouver': ('Ванкувер', 'Ванкувер'),
    'America/Mexico_City': ('Мехико', 'Мехіко'),
    'America/Sao_Paulo': ('Сан-Паулу', 'Сан-Паулу'),
    'America/Argentina/Buenos_Aires': ('Буэнос-Айрес', 'Буенос-Айрес'),
    'Australia/Sydney': ('Сидней', 'Сідней'),
  };
}
