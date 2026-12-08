import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

import 'app_theme.dart';

/// Единая модель тем: палитра (акцент) × режим (свет/тьма) × вариант × AMOLED.
///
/// Раньше было 25 захардкоженных [AppTheme] — часть «светлые», часть «тёмные».
/// Теперь палитра — это ОДИН акцент, а свет/тьма — отдельный бесплатный тумблер.
/// Любой акцент раскрывается в обоих режимах через M3 ([ColorScheme.fromSeed]),
/// а узнаваемость («розовая — розовая») ведёт сам акцент, не производный tertiary.

/// Режим: светлый, тёмный, как в системе. Бесплатный тумблер поверх палитры.
enum AppThemeMode { light, dark, system }

extension AppThemeModeX on AppThemeMode {
  /// Разрешить в конкретную яркость. Для [system] берётся текущая яркость ОС.
  Brightness resolve() => switch (this) {
        AppThemeMode.light => Brightness.light,
        AppThemeMode.dark => Brightness.dark,
        AppThemeMode.system =>
          PlatformDispatcher.instance.platformBrightness,
      };
}

/// Вариант схемы: мягкий (по умолчанию), «сочно», «точь-в-точь».
enum SchemeFlavor { soft, juicy, exact }

extension SchemeFlavorX on SchemeFlavor {
  DynamicSchemeVariant get variant => switch (this) {
        SchemeFlavor.soft => DynamicSchemeVariant.tonalSpot,
        SchemeFlavor.juicy => DynamicSchemeVariant.vibrant,
        SchemeFlavor.exact => DynamicSchemeVariant.fidelity,
      };
}

/// Цель палитры: за именем стоит вещь, а у вещи свой оттенок, своя светлота и
/// своя мера насыщенности.
///
/// Одного акцента для этого мало. Схема M3 берёт из сида ТОЛЬКО оттенок, а
/// хрому и тон назначает сама — у всех 25 палитр выходило ровно 36 и 40. При
/// тоне 40 персик физически не может быть персиком: получается коричневый.
/// Розовая и вишнёвая при этом различались на четыре градуса оттенка, то есть
/// не различались вовсе (жалобы 8 августа 2026).
///
/// [hue] и [tone] задаёт предмет, [k] — доля от предельной насыщенности,
/// достижимой в sRGB на этой паре. Единица = край экрана. Ниже единицы —
/// сознательно приглушённые: песок не бывает кислотным, графит вообще без цвета.
class PaletteTarget {
  /// Вещь, по которой назван цвет. Держит расчёт честным: если правка уводит
  /// цвет от предмета, это видно по имени, а не по числам.
  final String thing;
  final double hue;
  final double tone;
  final double k;

  const PaletteTarget(this.thing, this.hue, this.tone, this.k);
}

/// Рисунок в кружке ленты палитр вместо четырёх квадрантов схемы.
///
/// У темы со своим фоном цвет акцента о ней ничего не говорит: тыквенный
/// «Хэллоуин» квадрантами читался бы ещё одной «Персиковой».
class PaletteBadge {
  final String asset;

  /// Цвет кружка под рисунком — фон самой темы.
  final Color background;

  const PaletteBadge(this.asset, this.background);
}

/// Сезон палитры: каждый год с [fromMonth]/[fromDay] до [untilMonth]/[untilDay]
/// (UTC, конец не входит) тема открыта всем. После сезона она остаётся у
/// тех, кто пришёл в приложение до его конца, а пришедшие позже ждут
/// следующего сезона. Сезон может переходить через Новый год («Новый год»:
/// с 1 декабря по 15 января) — тогда конец лежит в следующем году, а
/// [firstYear] — год, в котором начался первый сезон.
///
/// Решение владельца 19.10.2026 про «Хэллоуин»: бесплатен всем, кто
/// зарегистрирован до 1 ноября; кто пришёл позже, увидит его к следующему
/// Хэллоуину.
class PaletteSeason {
  final int fromMonth;
  final int fromDay;
  final int untilMonth;
  final int untilDay;

  /// Год первого сезона: раньше палитры не было вовсе.
  final int firstYear;

  /// Отметка «заходил в сезон» (приставка, к ней — год начала сезона: `ny2026`).
  /// Задана — после сезона тема остаётся только у тех, кому сервер поставил
  /// отметку в профиль (`users.season_keep`), а не у всех, кто пришёл раньше.
  /// Новый год — `ny` (владелец 29.11.2026: «у тех, кто заходил в декабре»).
  final String? keepMark;

  /// Тема сама встаёт всем один раз за сезон, в светлом режиме (владелец
  /// 29.11.2026: «новогодняя светлая тема у всех 1 декабря автоматически…
  /// поменяют — обратно само не встанет»). См. `UserData._applySeasonAuto`.
  final bool autoLight;

  const PaletteSeason({
    required this.fromMonth,
    required this.fromDay,
    required this.untilMonth,
    required this.untilDay,
    required this.firstYear,
    this.keepMark,
    this.autoLight = false,
  });

  bool get _wraps => untilMonth < fromMonth || (untilMonth == fromMonth && untilDay <= fromDay);
  DateTime _start(int y) => DateTime.utc(y, fromMonth, fromDay);
  DateTime _end(int y) => DateTime.utc(_wraps ? y + 1 : y, untilMonth, untilDay);

  /// Время по календарю телефона: местные часы читаются как есть, без
  /// перевода в UTC. 30.11.2026 владелец в 0:10 по Кишинёву потерял тему:
  /// по UTC первые два часа 1 декабря были ещё ноябрём. Сезон открывается и
  /// закрывается в полночь по часам человека, как зимний сундук.
  static DateTime _wall(DateTime d) =>
      d.isUtc ? d : DateTime.utc(d.year, d.month, d.day, d.hour, d.minute, d.second, d.millisecond);

  /// Год начала сезона, который идёт в [now]; null — сезон сейчас не идёт.
  int? runningYear(DateTime now) {
    final t = _wall(now);
    for (final y in [t.year, t.year - 1]) {
      if (!t.isBefore(_start(y)) && t.isBefore(_end(y))) return y >= firstYear ? y : null;
    }
    return null;
  }

  /// Открыта ли палитра человеку, пришедшему [registeredAt], в момент [now].
  /// [marks] — отметки сезонов из профиля; null — ещё не знаем.
  ///
  /// Неизвестная дата регистрации тему не отнимает: запись профиля иногда не
  /// поднимается с диска при живой сессии, и лучше показать тему лишний раз,
  /// чем отнять её у того, кто её застал. Неизвестные отметки — тоже: тогда
  /// решает дата регистрации, как до отметок.
  bool openFor(DateTime? registeredAt, DateTime now, {Set<String>? marks}) {
    final t = _wall(now);
    // Сезон, начавшийся в году [y]: конец в том же году или, если сезон
    // переходит через Новый год, в следующем.
    for (final y in [t.year, t.year - 1]) {
      if (!t.isBefore(_start(y)) && t.isBefore(_end(y))) return y >= firstYear;
    }
    // Последний закрывшийся сезон — самый поздний конец, который уже наступил.
    var y = t.year;
    while (_end(y).isAfter(t)) {
      y--;
    }
    if (y < firstYear) return false;
    final mark = keepMark;
    if (mark != null && marks != null) return marks.contains('$mark$y');
    if (registeredAt == null) return true;
    return registeredAt.toUtc().isBefore(_end(y));
  }
}

/// Открыта ли палитра человеку: у обычных палитр сезона нет, они открыты
/// всегда (платность решает владение, а не этот вопрос). [marks] — отметки
/// сезонов из профиля (`UserData.seasonMarks`), null — ещё не знаем.
bool paletteOpen(Palette p, {DateTime? registeredAt, required DateTime now, Set<String>? marks}) =>
    p.season?.openFor(registeredAt, now, marks: marks) ?? true;

/// Одна палитра: имя, акцент, платность. Индекс сохраняем прежним — на нём
/// висит владение (`owned_themes` на сервере), ломать нельзя.
class Palette {
  final int index;
  final String name;

  /// Сид для ПОВЕРХНОСТЕЙ: фон, карточки, разделители по-прежнему считает M3.
  /// Акцент из него больше не выводится — его задаёт [target].
  final Color accent;
  final bool isPremium;
  final int price;

  /// Каким должен получиться акцент. См. [PaletteTarget].
  final PaletteTarget target;

  /// Как разворачивать акцент в схему. По умолчанию `tonalSpot` — спокойный
  /// вариант, который не задирает насыщенность (`vibrant` делал зелёные и
  /// бирюзовые темы кислотными). Отдельным палитрам нужен свой: «Монохром»
  /// из холодно-серого сида получал голубую схему, серым его делает `neutral`.
  final DynamicSchemeVariant variant;

  /// Светлой версии у темы нет: режим «светлый» и AMOLED её не трогают.
  /// «Хэллоуин» нарисован ночью со страницы сундука, и светлый вариант,
  /// посчитанный из тыквенного сида, был бы другой темой.
  final bool darkOnly;

  /// Рисунок в кружке ленты, см. [PaletteBadge]. Палитры с рисунком стоят в
  /// ленте первыми среди готовых.
  final PaletteBadge? badge;

  /// Сезон, см. [PaletteSeason]. Пусто — палитра открыта всегда.
  final PaletteSeason? season;

  const Palette(this.index, this.name, this.accent,
      {this.isPremium = false,
      this.price = 0,
      this.variant = DynamicSchemeVariant.tonalSpot,
      this.darkOnly = false,
      this.badge,
      this.season,
      required this.target});
}

/// Предельная насыщенность, которую sRGB даёт на этой паре «оттенок и тон».
double _maxChroma(double hue, double tone) => Hct.from(hue, 200, tone).chroma;

/// Заливка темы: пилюли, лепестки, круглые кнопки, активная навигация —
/// всё, поверх чего лежит текст. Цвет держит палитру, а надпись поверх берётся
/// через [AppThemes.onColor].
Color paletteFill(Palette p, Brightness brightness) {
  final t = p.target;
  // В тёмном режиме тот же цвет поднимается по тону: на чёрном фоне тёмная
  // заливка тонет, а сочность держится насыщенностью, не светлотой.
  final raw = brightness == Brightness.light
      ? t.tone
      : math.min(t.tone + 12, 88.0);
  return Color(
      Hct.from(t.hue, _maxChroma(t.hue, _readableTone(raw)) * t.k,
              _readableTone(raw))
          .toInt());
}

/// Мёртвая зона светлоты, где надпись поверх не читается НИКАКАЯ.
///
/// Белому нужен фон темнее 0.183 по яркости, тёмному — светлее 0.226; между
/// ними обе надписи дают меньше 4.5 по WCAG. В тонах HCT это узкая полоса
/// 49–56, и заливка из неё выталкивается к ближайшему краю. Разница в три-четыре
/// тона глазом не ловится, а «Монохром», «Нордик» и «Тёмный лес» переставали
/// быть читаемыми ровно в ней.
double _readableTone(double tone) {
  const lo = 49.0, hi = 56.0;
  if (tone <= lo || tone >= hi) return tone;
  return (tone - lo) < (hi - tone) ? lo : hi;
}

/// Акцент для надписей и мелких значков НА ФОНЕ экрана: тот же оттенок, но тон
/// подобран под контраст. Одним цветом заливку и надпись не покрасить — на
/// светлом фоне надпись обязана быть тёмной, а персик обязан быть светлым.
Color paletteInk(Palette p, Brightness brightness) {
  final t = p.target;
  final light = brightness == Brightness.light;
  final tone = light ? 36.0 : 86.0;
  final chroma = math.min(_maxChroma(t.hue, tone) * t.k, 55.0);
  return Color(Hct.from(t.hue, chroma, tone).toInt());
}

/// 26 палитр. Акценты разведены по оттенку и светлоте (мин. ΔE ≈ 17.7), чтобы
/// каждая была различима и совпадала с названием. Бесплатны первые пять.
const List<Palette> kPalettes = [
  Palette(0, 'Розовая', Color(0xFFFF7E9B), target: PaletteTarget('лепесток шиповника', 5, 64, 0.86)),
  Palette(1, 'Фиолетовая', Color(0xFF6E4FC0), target: PaletteTarget('спелая слива', 300, 44, 0.92)),
  Palette(2, 'Голубая', Color(0xFF56AEE8), target: PaletteTarget('июльское небо', 240, 66, 0.88)),
  Palette(3, 'Персиковая', Color(0xFFE8895A), target: PaletteTarget('мякоть персика', 30, 73, 1.0)),
  Palette(4, 'Шалфейная', Color(0xFF8CAE7E), target: PaletteTarget('лист шалфея', 140, 66, 0.48)),
  Palette(5, 'Полуночная', Color(0xFF33406E), isPremium: true, price: 30, target: PaletteTarget('небо за полночь', 270, 30, 0.78)),
  Palette(6, 'Лавандовая', Color(0xFFCBA6E6), isPremium: true, price: 30, target: PaletteTarget('поле лаванды', 310, 70, 0.66)),
  Palette(7, 'Вишнёвая', Color(0xFFB03A63), isPremium: true, price: 30, target: PaletteTarget('спелая вишня', 0, 45, 0.95)),
  Palette(8, 'Мятная', Color(0xFF74D8BE), isPremium: true, price: 30, target: PaletteTarget('мятный лист', 170, 76, 0.82)),
  Palette(9, 'Закатная', Color(0xFFFF6A47), isPremium: true, price: 30, target: PaletteTarget('закат над морем', 45, 60, 1.0)),
  Palette(10, 'Монохром', Color(0xFF6E7178),
      isPremium: true, price: 30, variant: DynamicSchemeVariant.neutral, target: PaletteTarget('графит', 258, 52, 0.08)),
  Palette(11, 'Лесная', Color(0xFF276E3C), isPremium: true, price: 30, target: PaletteTarget('еловая хвоя', 150, 44, 0.9)),
  Palette(12, 'Океан', Color(0xFF1685A2), isPremium: true, price: 30, target: PaletteTarget('океан на глубине', 220, 54, 0.92)),
  Palette(13, 'Медовая', Color(0xFFF0A81C), isPremium: true, price: 30, target: PaletteTarget('гречишный мёд', 75, 74, 0.98)),
  Palette(14, 'Лимонная', Color(0xFF9FCB2E), isPremium: true, price: 30, target: PaletteTarget('лимонная цедра', 110, 82, 0.94)),
  Palette(15, 'Песочная', Color(0xFFCDBE96), isPremium: true, price: 30, target: PaletteTarget('песок у воды', 80, 82, 0.34)),
  Palette(16, 'Северное сияние', Color(0xFF7C5CFF), isPremium: true, price: 40, target: PaletteTarget('северное сияние', 285, 54, 0.98)),
  Palette(17, 'Бордовая', Color(0xFF7C2E38), isPremium: true, price: 30, target: PaletteTarget('бордо в бокале', 10, 32, 0.88)),
  Palette(18, 'Бирюзовая', Color(0xFF16C2CE), isPremium: true, price: 30, target: PaletteTarget('бирюза', 195, 70, 0.96)),
  Palette(19, 'Нордик', Color(0xFF40699E), isPremium: true, price: 30, target: PaletteTarget('фьорд', 250, 50, 0.66)),
  Palette(20, 'Угольная бирюза', Color(0xFF1E7E70), isPremium: true, price: 30, target: PaletteTarget('малахит', 185, 46, 0.88)),
  Palette(21, 'Кофе', Color(0xFF9C6E45), isPremium: true, price: 30, target: PaletteTarget('обжаренное зерно', 50, 44, 0.44)),
  Palette(22, 'Тёмный лес', Color(0xFF2FA355), isPremium: true, price: 30, target: PaletteTarget('чаща', 155, 40, 0.92)),
  Palette(23, 'Гранат', Color(0xFFE05A62), isPremium: true, price: 30, target: PaletteTarget('зерно граната', 15, 48, 0.92)),
  Palette(24, 'Тёмный мёд', Color(0xFFC8912E), isPremium: true, price: 30, target: PaletteTarget('тёмный мёд', 68, 60, 0.92)),
  // Макет «Б. Узор» (выбор владельца 19.10.2026): ночь хэллоуинского сундука,
  // тыквенная заливка и контуры предметов праздника по фону. Бесплатна всем,
  // кто застал Хэллоуин; сезон каждый год с 1 октября по 31 октября.
  Palette(25, 'Хэллоуин', Color(0xFFF0924A),
      darkOnly: true,
      season: PaletteSeason(
          fromMonth: 10, fromDay: 1, untilMonth: 11, untilDay: 1, firstYear: 2026),
      badge: PaletteBadge(
          'assets/images/themes/halloween_pumpkin.webp', Color(0xFF1E1729)),
      target: PaletteTarget('тыква', 54, 69, 0.77)),
  // Макет «Б. Листопад» (31.10.2026): терракота и мох на сливочном, тёмная —
  // печёная глина на тёплом угле, листья падают за интерфейсом. Решение
  // владельца 08.11.2026: бесплатна всем в ноябре, сундук «Уютная осень» идёт
  // до 30 ноября; после остаётся у тех, кто её застал.
  Palette(26, 'Уютная осень', Color(0xFFC9603F),
      season: PaletteSeason(
          fromMonth: 11, fromDay: 1, untilMonth: 12, untilDay: 1, firstYear: 2026),
      badge: PaletteBadge(
          'assets/images/themes/autumn_badge.webp', Color(0xFFFBF1E5)),
      target: PaletteTarget('терракота', 35, 53, 0.61)),
  // Макет «Новогодняя тема со снежками» (27.11.2026): тёмная — ночь зимнего
  // сундука, светлая — красный и белый; снег и снежки за интерфейсом.
  // Сезон как у зимнего сундука: всем с 1 декабря по 15 января, потом
  // остаётся у тех, кто заходил в приложение в декабре (отметка `ny<год>`,
  // владелец 29.11.2026).
  Palette(27, 'Новый год', Color(0xFFD8413B),
      season: PaletteSeason(
          fromMonth: 12, fromDay: 1, untilMonth: 1, untilDay: 16, firstYear: 2026,
          keepMark: 'ny', autoLight: true),
      badge: PaletteBadge(
          'assets/images/themes/newyear_badge.webp', Color(0xFF16203A)),
      target: PaletteTarget('новогодний красный', 25, 50, 0.7)),
];

/// Вариант схемы для палитры при выбранной насыщенности.
///
/// «Мягкий» вариант палитра вправе уточнить: «Монохром» из холодно-серого сида
/// получает у `tonalSpot` голубую схему и серым не выглядит. Правило живёт
/// здесь одно на всех — кружок в ленте палитр обязан показывать ровно ту
/// схему, которую человек получит, иначе он врёт: до 11 августа 2026 кружок
/// считал вариант только по насыщенности, и «Монохром» рисовался копией
/// «Нордика» — все четыре квадранта совпадали до пикселя.
DynamicSchemeVariant variantOf(Palette p, SchemeFlavor flavor) =>
    flavor == SchemeFlavor.soft ? p.variant : flavor.variant;

Palette paletteByIndex(int index) =>
    (index >= 0 && index < kPalettes.length) ? kPalettes[index] : kPalettes[0];

// ── Цветовая математика (совпадает с утверждённым макетом) ──
Color _lighten(Color c, double f) => Color.lerp(c, Colors.white, f)!;
Color _darken(Color c, double f) => Color.lerp(c, Colors.black, f)!;

/// Собирает [AppTheme] из палитры и режима. Все поверхности/текст — из M3-схемы
/// (tonalSpot/vibrant/fidelity), а идентичность (primary, hero) — из самого
/// акцента. В тёмном режиме тёмные акценты подсвечиваются, чтобы не тонуть.
/// Насыщенность акцента под выбранную «сочность».
///
/// Крутится ТОЛЬКО хрома: оттенок и светлота остаются, поэтому вишня остаётся
/// вишней, а не уезжает в малину. Почти нейтральное (хрома ниже шести) не
/// трогаем вовсе — иначе «Монохром» на «сочно» перестал бы быть серым.
Color _juice(Color c, SchemeFlavor f) {
  if (f == SchemeFlavor.soft) return c;
  final h = Hct.fromInt(c.toARGB32());
  if (h.chroma < 6) return c;

  // Одной хромы мало. Пастельный акцент вроде розового `#FF7E8B` уже стоит на
  // пределе, достижимом в sRGB для своей светлоты, и множитель на нём не
  // делает ничего — переключатель снова выглядел бы мёртвым. Густота цвета
  // берётся тоном: чем ниже тон, тем выше достижимая насыщенность. Поэтому
  // «сочно» и «точь-в-точь» сначала опускают светлоту, а уже на новом тоне
  // выбирают предел.
  final drop = f == SchemeFlavor.juicy ? 7.0 : 14.0;
  // В тёмной теме опускать некуда: акцент там светлый именно для того, чтобы
  // читаться на чёрном, и уводить его вниз значит топить надпись.
  // Тон только опускаем и только до тридцати: ниже цвет перестаёт быть собой
  // и становится почти чёрным. Порога «не ниже исходного» тут нет намеренно —
  // у тёмных акцентов вроде угольной бирюзы насыщенность уже на пределе sRGB,
  // и единственная оставшаяся густота берётся светлотой.
  final tone = math.max(h.tone - drop, 30.0);
  final limit = _maxChroma(h.hue, tone);
  final chroma = f == SchemeFlavor.juicy
      ? math.min(h.chroma * 1.35, limit)
      : limit; // «точь-в-точь» — предел, достижимый в sRGB на этом оттенке
  return Color(Hct.from(h.hue, chroma, tone).toInt());
}

/// Ручная тема с подкрученным акцентом.
///
/// Фон, карточки, текст и разделители не трогаем: «сочность» про цвет темы, а
/// не про то, чтобы залить страницу. Меняются ровно те поля, которыми красятся
/// цветные места — заливки, значки, круг, активная навигация.
/// Выбранная подложка отличается от невыбранной. `primaryContainer` (выбранный
/// чип, плитка) рисуется рядом с `surfaceContainerHigh` (невыбранные): у
/// «Нового года» и четырёх палитр их разделяло 5–7 единиц, и выбор было не
/// разглядеть (владелец 29.11.2026: «на других экранах то же самое
/// исправь»). Ближе 10 — шагаем по тону от фона (в светлой темнее, в тёмной
/// светлее) и чуть поднимаем насыщенность, оттенок не трогаем.
/// Сторож — test/theme/screen_background_contrast_test.dart.
Color _apartFrom(Color c, Color from, Brightness brightness) {
  double d(Color a) => math.sqrt(math.pow((a.r - from.r) * 255, 2) +
      math.pow((a.g - from.g) * 255, 2) +
      math.pow((a.b - from.b) * 255, 2));
  if (d(c) >= 10) return c;
  final h = Hct.fromInt(c.toARGB32());
  final step = brightness == Brightness.dark ? 1.5 : -1.5;
  for (var i = 1; i <= 12; i++) {
    final next = Color(Hct.from(h.hue, h.chroma + i, h.tone + step * i).toInt());
    if (d(next) >= 10) return next;
  }
  return c;
}

AppTheme _juiced(AppTheme t, SchemeFlavor f, Palette p) {
  Color j(Color c) => _juice(c, f);
  final accent = j(t.primary);
  // Схема нужна даже когда цвета не меняются. `ProfileTheme` строит её из
  // `AppTheme.primary`, а `fromSeed` отдаёт по сиду ПРОИЗВОДНЫЙ тон — из-за
  // этого лист «Хочу с тобой» красился бледнее главной. Кладём схему рядом с
  // темой и подменяем в ней акцентные роли своими цветами.
  //
  // Тема со своей схемой отдаёт её целиком: у «Хэллоуина» поверхности
  // ночные, а из тыквенного сида они вышли бы тёплыми коричневыми.
  final base = t.scheme ??
      ColorScheme.fromSeed(
        seedColor: accent,
        brightness: t.brightness,
        dynamicSchemeVariant: p.variant,
      );
  // Подложка выбранного — та же для primaryContainer и primaryLight.
  final light = _apartFrom(j(t.primaryLight), base.surfaceContainerHigh, t.brightness);
  final scheme = base.copyWith(
    primary: accent,
    onPrimary: AppThemes.onColor(accent, mode: t.brightness),
    // Контейнер — светлая тональная подложка, а НЕ тот же акцент. Пока они
    // совпадали, значок цветом `primary` на подложке `primaryContainer`
    // становился цветом по цвету: в выборе типа связи иконок не было видно
    // вовсе.
    primaryContainer: light,
    onPrimaryContainer: accent,
  );
  return AppTheme(
    index: t.index,
    name: t.name,
    primary: accent,
    accentFill: t.accentFill == null ? null : j(t.accentFill!),
    primaryLight: light,
    bgGradient: t.bgGradient,
    bgImageUrl: t.bgImageUrl,
    bgPattern: t.bgPattern,
    bgLeaves: t.bgLeaves,
    bgSnow: t.bgSnow,
    heroGradient: t.heroGradient.map(j).toList(),
    heroGlassOpacity: t.heroGlassOpacity,
    heroToggleBorder: t.heroToggleBorder,
    heroToggleSelectedColor: j(t.heroToggleSelectedColor),
    cardSurface: t.cardSurface,
    cardBorder: t.cardBorder,
    iconDraw: j(t.iconDraw),
    iconMood: j(t.iconMood),
    iconCalendar: j(t.iconCalendar),
    iconPost: j(t.iconPost),
    navActiveBg: j(t.navActiveBg),
    navActiveIcon: j(t.navActiveIcon),
    promptButtonColor: j(t.promptButtonColor),
    timerDialBackground: j(t.timerDialBackground),
    isPremium: t.isPremium,
    price: t.price,
    brightness: t.brightness,
    scheme: scheme,
    textPrimary: t.textPrimary,
    textSecondary: t.textSecondary,
    textMuted: t.textMuted,
    surfaceMuted: t.surfaceMuted,
    divider: t.divider,
  );
}

AppTheme buildAppTheme(
  Palette p,
  Brightness brightness, {
  SchemeFlavor flavor = SchemeFlavor.soft,
  bool amoled = false,
}) {
  // У ночной темы светлой версии нет, и AMOLED её чёрным не красит: фон
  // «Хэллоуина» — ночь со страницы сундука, а не чернота. Режим человека при
  // этом не трогаем: выберет другую тему — вернётся его светлый.
  if (p.darkOnly && (brightness != Brightness.dark || amoled)) {
    return buildAppTheme(p, Brightness.dark, flavor: flavor);
  }

  // Тема, нарисованная руками, выигрывает у вычисленной.
  //
  // Двадцать светлых и пять тёмных тем подобраны попарно: винная вишня на
  // бледно-розовом, белые карточки, пыльно-розовый трек круга. Вычисленная
  // схема этого не воспроизводит — она берёт из сида только оттенок, и
  // вишнёвая уезжала в кричащую маджентовую. Поэтому там, где ручная тема
  // есть в нужной яркости, отдаём её как есть; считаем только сочетания,
  // которых до появления тёмного режима не существовало (тёмные версии
  // двадцати светлых палитр и светлые версии пяти тёмных).
  // У своей темы ручной пары нет вовсе, а `byIndex` на её индексе (за тысячей)
  // молча отдаёт ПЕРВУЮ готовую палитру — розовую. Пока это не проверялось,
  // цвет из фотографии и из пикера не доезжал никуда: кружок в ленте зелёный и
  // с галочкой, а приложение оставалось розовым (снимки человека, 18.08.2026).
  // Стережёт test/theme/custom_theme_applies_test.dart.
  final own = isCustomPaletteIndex(p.index);
  final legacy = own ? null : AppThemes.byIndex(p.index);
  // AMOLED красит только тёмную: в светлом режиме он ничего не меняет, а с
  // ним тема уходила в формулу и теряла снег «Нового года» (письмо 08.12.2026).
  final blackout = amoled && brightness == Brightness.dark;
  if (legacy != null && legacy.brightness == brightness && !blackout) {
    return _juiced(legacy, flavor, p);
  }
  // Тёмная версия, тоже нарисованная руками («Уютная осень»): в списке тем на
  // номер помещается одна, вторая лежит парой.
  final pair = own ? null : AppThemes.darkPairs[p.index];
  if (pair != null && brightness == Brightness.dark && !amoled) {
    return _juiced(pair, flavor, p);
  }
  // Снег, листопад и узор нарисованы у темы руками поверх цветов. Формула их
  // не знает, поэтому берём у ручной темы той же яркости, иначе у любой.
  final decor = brightness == Brightness.dark ? (pair ?? legacy) : legacy;

  // Сид считаем от акцента ручной темы, а не от цели палитры: так тёмная
  // вишнёвая остаётся роднёй светлой вишнёвой, а не отдельным цветом. У своей
  // темы ручного акцента нет — берём заливку, посчитанную из её цели: тон там
  // уже зажат в читаемые границы, чистый чёрный и белый темой не станут.
  final seedColor = legacy?.primary ?? paletteFill(p, Brightness.light);
  final src = Hct.fromInt(seedColor.toARGB32());
  final s = ColorScheme.fromSeed(
    seedColor: seedColor,
    brightness: brightness,
    dynamicSchemeVariant: variantOf(p, flavor),
  );
  final dark = brightness == Brightness.dark;

  // Акцентов ДВА. Заливка держит цвет темы (`fill`), а надпись и мелкие
  // значки на фоне — контраст (`ink`). Оттенок у них общий, так что тема
  // остаётся собой. В тёмной заливка поднимается по тону: на чёрном фоне
  // винный тон тонет, и цвет держится светлотой, а не насыщенностью.
  final fillTone = dark ? math.min(math.max(src.tone + 24, 58.0), 80.0) : src.tone;
  final fill = _juice(
      Color(Hct.from(src.hue, src.chroma, fillTone).toInt()), flavor);
  final acc = _juice(
      Color(Hct.from(src.hue, math.min(src.chroma, 55), dark ? 86.0 : 36.0)
          .toInt()),
      flavor);

  final card = (dark && amoled) ? const Color(0xFF181818) : s.surfaceContainerHigh;
  final bg1 = (dark && amoled) ? const Color(0xFF000000) : s.surface;
  final bg2 =
      (dark && amoled) ? const Color(0xFF000000) : s.surfaceContainerLow;
  // Фон второстепенных экранов. В светлом — нейтральный, как у обычных
  // палитр: ступень `Highest` здесь давала фон, на котором клетки календаря и
  // кнопки той же ступени пропадали (screen_background_contrast_test.dart).
  final muted = (dark && amoled)
      ? const Color(0xFF222222)
      : dark
          ? s.surfaceContainerHighest
          : const Color(0xFFF2F2F4);

  return AppTheme(
    index: p.index,
    name: p.name,
    isPremium: p.isPremium,
    price: p.price,
    brightness: brightness,
    // Схема едет вместе с темой: экраны на M3 берут её как есть, а не собирают
    // заново из `primary` — тот уже производный, и повторный сид терял вариант.
    // Акценты в ней подменены на наши: `primary` — надпись (контраст),
    // `primaryContainer` — заливка (цвет темы). Так сочность доезжает до всех
    // экранов на ролях M3 без обхода полутысячи мест руками.
    scheme: s.copyWith(
      primary: acc,
      onPrimary: AppThemes.onColor(acc, mode: brightness),
      primaryContainer: fill,
      onPrimaryContainer: AppThemes.onColor(fill, mode: brightness),
    ),
    primary: acc,
    accentFill: fill,
    primaryLight: Color.alphaBlend(
      fill.withValues(alpha: dark ? 0.30 : 0.42),
      s.surfaceContainerHigh,
    ),
    bgGradient: [bg1, bg2],
    bgPattern: decor?.bgPattern,
    bgLeaves: decor?.bgLeaves,
    bgSnow: decor?.bgSnow,
    // Hero — крупная заливка, ей нужен цвет темы, а не тон надписи.
    heroGradient: [_lighten(fill, 0.04), _darken(fill, 0.18)],
    heroGlassOpacity: 0.20,
    heroToggleBorder: !dark,
    heroToggleSelectedColor: acc,
    cardSurface: card,
    cardBorder: s.outlineVariant,
    iconDraw: acc,
    iconMood: acc,
    iconCalendar: acc,
    iconPost: acc,
    // Подложка активного пункта — заливка, значок поверх неё считает onColor.
    navActiveBg: fill,
    navActiveIcon: AppThemes.onColor(fill, mode: brightness),
    // Кнопка подсказки — заливка с текстом поверх.
    promptButtonColor: fill,
    // Лепестки занимают половину экрана, поэтому чистый `primaryContainer`
    // давал грязное пятно: охру у Медовой, хаки у Лимонной, ржавчину у
    // Персиковой. Приглушение тональной поверхностью спасло светлые темы, а
    // тёмные — нет: на чёрном фоне светлый акцент, размешанный на четверть,
    // даёт мутный `#64484E`, и это второй по площади цвет всего экрана.
    // В тёмной теме трек берём чистой поверхностью: круг становится спокойным
    // кольцом, на котором заполненный сектор читается цветом темы.
    timerDialBackground: dark
        ? s.surfaceContainerHigh
        : Color.alphaBlend(
            fill.withValues(alpha: 0.34),
            s.surfaceContainerHigh,
          ),
    textPrimary: s.onSurface,
    textSecondary: s.onSurfaceVariant,
    textMuted: s.outline,
    surfaceMuted: muted,
    divider: s.outlineVariant,
  );
}

// ═══════════════════════════════════════════════════
//  СВОИ ТЕМЫ (Togetherly+)
// ═══════════════════════════════════════════════════

/// Сколько своих тем держит один человек. Пять — потому что лента палитр
/// горизонтальная: больше просто не разглядеть, не пролистав готовые.
const int kMaxCustomThemes = 5;

/// Свои темы нумеруются с тысячи. Индексы готовых палитр трогать нельзя — на
/// них висит владение (`owned_themes`), а сохранённый `theme_id` у людей уже
/// лежит в базе. Тысяча оставляет запас на новые готовые палитры.
const int _kCustomIndexBase = 1000;

int customPaletteIndex(int slot) => _kCustomIndexBase + slot;

bool isCustomPaletteIndex(int index) =>
    index >= _kCustomIndexBase && index < _kCustomIndexBase + kMaxCustomThemes;

int customPaletteSlot(int index) => index - _kCustomIndexBase;

/// Палитра из цвета, который принёс человек.
///
/// Готовым палитрам цель пишут руками под предмет («мякоть персика»), здесь её
/// снимают с самого цвета: оттенок и светлота берутся как есть, а `k` — доля
/// от предельной насыщенности на этой паре. У чёрного и белого предел равен
/// нулю, поэтому деление прикрыто: иначе `k` уходит в NaN и тема гаснет вся.
Palette customPalette(Color seed, {required int slot, String name = ''}) {
  final hct = Hct.fromInt(seed.toARGB32());
  final tone = hct.tone.clamp(_kCustomToneFloor, _kCustomToneCeiling);
  final limit = _maxChroma(hct.hue, tone);
  final k = limit <= 0 ? 0.0 : (hct.chroma / limit).clamp(0.0, 1.0);
  return Palette(
    customPaletteIndex(slot),
    name,
    seed,
    target: PaletteTarget('свой цвет', hct.hue, tone, k),
    variant: k < _kCustomGreyK
        ? DynamicSchemeVariant.neutral
        : DynamicSchemeVariant.tonalSpot,
  );
}

/// Границы светлоты для своего цвета.
///
/// Тоном красятся кнопки и активная навигация. Чистый чёрный делает их
/// чёрными, чистый белый растворяет в фоне светлой темы: и то и другое
/// перестаёт быть темой, оставаясь формально верным цветом.
const double _kCustomToneFloor = 20.0;
const double _kCustomToneCeiling = 88.0;

/// Ниже этой доли насыщенности цвет считается обесцвеченным и разворачивается
/// нейтральной схемой — иначе M3 дотягивает серое до голубого, как когда-то у
/// «Монохрома».
const double _kCustomGreyK = 0.12;
