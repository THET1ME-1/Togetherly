import 'package:flutter/material.dart';

import '../utils/readable_text.dart';

/// Узор поверх фона страницы: контуры предметов одним цветом, как обои в чате.
///
/// Плитка — белая маска, в ней важна только прозрачность. Цвет и силу даёт
/// [tint] вместе со своей прозрачностью: оттенок правится числом, без
/// перерисовки файла.
@immutable
class ThemePattern {
  final String asset;
  final Color tint;

  /// Во сколько раз плитка крупнее точки экрана. Файл в 1080 точек при
  /// плотности 3 ложится на экран квадратом в 360.
  final double density;

  const ThemePattern({
    required this.asset,
    required this.tint,
    this.density = 3,
  });
}

/// Листопад за интерфейсом: листья медленно падают по всему фону, каждый со
/// своей скоростью, и поворачиваются на лету (макет «Б. Листопад» темы
/// «Уютная осень», 31.10.2026).
@immutable
class ThemeLeaves {
  /// Картинки листьев; листья перебирают их по кругу.
  final List<String> assets;

  /// Насколько листья видны: на тёмном фоне их приглушают, иначе слишком
  /// яркие.
  final double opacity;

  const ThemeLeaves({required this.assets, this.opacity = 0.85});
}

/// Снегопад темы («Новый год»): белые хлопья и изредка снежки, которые
/// можно поймать касанием и бросить партнёру.
class ThemeSnow {
  /// Обводка хлопьев. На светлом фоне белое без неё пропадает, на тёмном
  /// не нужна (прозрачная).
  final Color rim;

  /// Насколько снег виден.
  final double opacity;

  const ThemeSnow({this.rim = const Color(0x00000000), this.opacity = 1});
}

/// Описание одной темы приложения.
///
/// Чтобы добавить новую тему — создай [AppTheme] и добавь в [AppThemes.all].
/// Все цвета задаются в одном месте, без `if (isPurple)` по всему коду.
class AppTheme {
  /// Уникальный id (совпадает с индексом в [AppThemes.all])
  final int index;

  /// Отображаемое название
  final String name;

  // ── Основные акцентные цвета ─────────────────────────────────────────────

  /// Акцент для НАДПИСЕЙ и мелких значков поверх фона: тон подобран под
  /// контраст, оттенок — от палитры. Для заливок берётся [fillColor].
  final Color primary;

  /// Цвет ЗАЛИВКИ: пилюли, лепестки, круглые кнопки, hero, активная навигация.
  /// Здесь живёт настоящий цвет темы — персик остаётся персиком, потому что его
  /// не нужно тянуть к контрасту: надпись поверх считает [AppThemes.onColor].
  /// Пусто у статических `AppThemes.*` — там заливка совпадает с [primary].
  final Color? accentFill;

  /// Светлый вариант primary (фоны чипов, контейнеров)
  final Color primaryLight;

  // ── Фон страницы ─────────────────────────────────────────────────────────

  /// Цвета градиента фона [сверху, снизу]
  final List<Color> bgGradient;

  /// Картинка фона вместо градиента. Сейчас не задана ни у одной темы: обои
  /// жили в Firebase Storage и умерли вместе с ним (402), рисуется градиент.
  final String? bgImageUrl;

  /// Узор поверх фона главной, под всеми вкладками. Есть только у тем с
  /// рисунком («Хэллоуин»), у прочих пусто.
  final ThemePattern? bgPattern;

  /// Листопад за интерфейсом, под всеми вкладками. Есть только у «Уютной
  /// осени», у прочих пусто.
  final ThemeLeaves? bgLeaves;

  /// Снегопад со снежками за интерфейсом, под всеми вкладками. Есть только у
  /// «Нового года», у прочих пусто.
  final ThemeSnow? bgSnow;

  // ── Hero-карточка (ExpandableTimerCard) ──────────────────────────────────

  /// Цвета градиента карточки [начало, конец]
  final List<Color> heroGradient;

  /// Прозрачность стеклянных элементов внутри карточки (стрелка, тоггл)
  final double heroGlassOpacity;

  /// Показывать ли белую рамку на переключателе Days/Months/Time
  final bool heroToggleBorder;

  /// Цвет текста активного пункта тоггла
  final Color heroToggleSelectedColor;

  // ── Поверхности обычных карточек ─────────────────────────────────────────

  /// Фон карточек (Connect Prompt, Memory Lane и т.д.)
  final Color cardSurface;

  /// Цвет рамки карточек
  final Color cardBorder;

  // ── Иконки кнопок быстрых действий ───────────────────────────────────────

  final Color iconDraw;
  final Color iconMood;
  final Color iconCalendar;
  final Color iconPost;

  // ── Нижняя навигация ───────────────────────────────────────────────────

  /// Фон активной кнопки навигации
  final Color navActiveBg;

  /// Цвет иконки активного пункта навигации
  final Color navActiveIcon;

  /// Цвет кнопки "Ответить на вопрос" в Daily Reflection
  final Color promptButtonColor;

  /// Цвет фона лепестков таймера (PetalTimerDial)
  final Color timerDialBackground;

  /// Премиум-тема (требует разблокировки за Коины)
  final bool isPremium;

  /// Стоимость в Коинах (актуально только если [isPremium])
  final int price;

  // ── Тёмная тема (яркость + семантические токены) ─────────────────────────
  // Позволяют одной теме быть по-настоящему тёмной (тёмные карточки + светлый
  // текст). Все дефолты = прежние СВЕТЛЫЕ значения, поэтому 20 существующих тем
  // не меняются: они просто не передают эти параметры.

  /// Яркость темы. Управляет ColorScheme/scaffold/меню в `main._buildTheme`.
  final Brightness brightness;

  /// Схема, из которой эта тема собрана. Едет вместе с темой, потому что
  /// восстановить её по [primary] нельзя: `primary` — уже производный тон, и
  /// повторный `fromSeed` по нему теряет и хрому, и выбранный человеком вариант
  /// («сочный» скатывался в «мягкий»: `#BB005B` → `#8D4A5D`). Пусто у
  /// статических `AppThemes.*` — они собраны руками, схемы за ними нет.
  final ColorScheme? scheme;

  /// Основной текст на карточках и фоне (заголовки, значения). Заменяет
  /// хардкоженные `Colors.grey.shade900` / `Color(0xFF2A2A2A)` в виджетах.
  final Color textPrimary;

  /// Вторичный текст (подзаголовки, описания). Заменяет `grey.shade700/600`.
  final Color textSecondary;

  /// Приглушённый текст (подписи, плейсхолдеры, метки). Заменяет `grey.shade500/400`.
  final Color textMuted;

  /// Вторичная поверхность (чипы, поля ввода, приподнятые блоки внутри карточки).
  /// Заменяет `grey.shade100/200`.
  final Color surfaceMuted;

  /// Разделители и тонкие границы. Заменяет `grey.shade200/300`.
  final Color divider;

  const AppTheme({
    required this.index,
    required this.name,
    required this.primary,
    this.accentFill,
    required this.primaryLight,
    required this.bgGradient,
    this.bgImageUrl,
    this.bgPattern,
    this.bgLeaves,
    this.bgSnow,
    required this.heroGradient,
    required this.heroGlassOpacity,
    required this.heroToggleBorder,
    required this.heroToggleSelectedColor,
    required this.cardSurface,
    required this.cardBorder,
    required this.iconDraw,
    required this.iconMood,
    required this.iconCalendar,
    required this.iconPost,
    required this.navActiveBg,
    required this.navActiveIcon,
    required this.promptButtonColor,
    required this.timerDialBackground,
    this.isPremium = false,
    this.price = 0,
    this.brightness = Brightness.light,
    this.scheme,
    this.textPrimary = const Color(0xFF212121),
    this.textSecondary = const Color(0xFF616161),
    this.textMuted = const Color(0xFF9E9E9E),
    this.surfaceMuted = const Color(0xFFF2F2F4),
    this.divider = const Color(0xFFE0E0E0),
  });

  /// Тема тёмная? Удобный флаг для виджетов (например выбрать оттенок тени).
  bool get isDark => brightness == Brightness.dark;

  /// Цвет ЗАЛИВКИ акцентного/активного элемента, ПОВЕРХ которого лежит текст
  /// или иконка: FAB, круглые кнопки, заполненные лепестки таймера, ячейка
  /// «сегодня», активный пункт навигации.
  ///
  /// Заливка — это всегда сам цвет темы. Раньше светлый акцент в тёмной теме
  /// подменялся графитом: сработало на семи палитрах из 25 (Мятная, Лимонная,
  /// Бирюзовая, Медовая, Персиковая, Лавандовая, Песочная), и купленная за
  /// монеты «Мятная» в тёмном режиме становилась серой. Подмена осталась от
  /// времён, когда текст поверх заливки был жёстко белым; теперь его считает
  /// [AppThemes.onColor] по настоящему контрасту WCAG, и на светлой мяте он
  /// сам берётся тёмным. Пятна «белым по белому» больше не бывает.
  Color get fillColor => accentFill ?? primary;
}

// ─────────────────────────────────────────────────────────────────────────────
// Все доступные темы
// Чтобы добавить новую — создай AppTheme ниже и добавь в [all].
// ─────────────────────────────────────────────────────────────────────────────
abstract final class AppThemes {

  // ── 0: Розовая ────────────────────────────────────────────────────────────
  static const pink = AppTheme(
    index: 0,
    name: 'Розовая',
    primary: Color(0xFFFF7E8B),
    primaryLight: Color(0xFFFEEAF1),
    bgGradient: [Color(0xFFFFE8DC), Color(0xFFFFE8DC), Color(0xFFFFF0EA)],
    heroGradient: [Color(0xFFFFB4B0), Color(0xFFFF8E9E)],
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFFF7E8B), // == primary
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFE5E5E5),
    iconDraw: Color(0xFFFF7E8B),
    iconMood: Color(0xFFFF7E8B),
    iconCalendar: Color(0xFFFF7E8B),
    iconPost: Color(0xFFFF7E8B),
    navActiveBg: Color(0xFFF9E4E2),
    navActiveIcon: Color(0xFFFF7E8B),
    promptButtonColor: Color(0xFFFF7E8B),
    timerDialBackground: Color(0xFFFFB3BD),
  );

  // ── 1: Фиолетовая (Lavender) ──────────────────────────────────────────────
  static const purple = AppTheme(
    index: 1,
    name: 'Фиолетовая',
    primary: Color(0xFF9B86BD), // Calming Lavender
    primaryLight: Color(0xFFE6E6FA), // Soft Lavender
    bgGradient: [
      Color(0xFFE6E6FA),
      Color(0xFFF3F0FF),
    ], // lavender → soft lavender
    heroGradient: [Color(0xFF6C5B7B), Color(0xFF352F44)], // deep purple
    heroGlassOpacity: 0.22,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF352F44), // глубокий фиолетовый
    cardSurface: Color(0xFFFDFDFF),
    cardBorder: Color(0xFFDDDDEE),
    iconDraw: Color(0xFF9B86BD),
    iconMood: Color(0xFF9B86BD),
    iconCalendar: Color(0xFF9B86BD),
    iconPost: Color(0xFF9B86BD),
    navActiveBg: Color(0xFFEDE7F6),
    navActiveIcon: Color(0xFF9B86BD),
    promptButtonColor: Color(0xFF9B86BD),
    timerDialBackground: Color(0xFFDBCEEC),
  );

  // ── 2: Голубая (Dusty Sky) ────────────────────────────────────────────────
  static const blue = AppTheme(
    index: 2,
    name: 'Голубая',
    primary: Color(0xFF7898BF), // пыльно-голубой с тёплым оттенком
    primaryLight: Color(0xFFEAF2FA),
    bgGradient: [Color(0xFFEBF2F9), Color(0xFFF5F9FE)],
    heroGradient: [Color(0xFFA8C6DE), Color(0xFF7898BF)],
    heroGlassOpacity: 0.18,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF4D7099),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFD6E6F4),
    iconDraw: Color(0xFF7898BF),
    iconMood: Color(0xFF7898BF),
    iconCalendar: Color(0xFF7898BF),
    iconPost: Color(0xFF7898BF),
    navActiveBg: Color(0xFFE6F0FA),
    navActiveIcon: Color(0xFF7898BF),
    promptButtonColor: Color(0xFF7898BF),
    timerDialBackground: Color(0xFFC1D6EB),
  );

  // ── 3: Персиковая (Soft Peach) ─────────────────────────────────────────────
  static const orange = AppTheme(
    index: 3,
    name: 'Персиковая',
    primary: Color(0xFFCF7E5E), // мягкий тёплый терракот
    primaryLight: Color(0xFFFDF3EE),
    bgGradient: [Color(0xFFFEF4EE), Color(0xFFFFFBF8)],
    heroGradient: [Color(0xFFE5AA8E), Color(0xFFCF7E5E)],
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFCF7E5E),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFEDE4DC),
    iconDraw: Color(0xFFCF7E5E),
    iconMood: Color(0xFFCF7E5E),
    iconCalendar: Color(0xFFCF7E5E),
    iconPost: Color(0xFFCF7E5E),
    navActiveBg: Color(0xFFFDF2EB),
    navActiveIcon: Color(0xFFCF7E5E),
    promptButtonColor: Color(0xFFCF7E5E),
    timerDialBackground: Color(0xFFF1CBB6),
  );

  // ── 4: Шалфейная (Warm Sage) ─────────────────────────────────────────────
  static const green = AppTheme(
    index: 4,
    name: 'Шалфейная',
    primary: Color(0xFF7EA876), // тёплый мягкий шалфей
    primaryLight: Color(0xFFEBF5E6),
    bgGradient: [Color(0xFFF2F8EF), Color(0xFFFAFDF8)],
    heroGradient: [Color(0xFFA8C9A2), Color(0xFF7EA876)],
    heroGlassOpacity: 0.22,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF4E7649),
    cardSurface: Color(0xFFFBFDF9),
    cardBorder: Color(0xFFD4ECCE),
    iconDraw: Color(0xFF7EA876),
    iconMood: Color(0xFF7EA876),
    iconCalendar: Color(0xFF7EA876),
    iconPost: Color(0xFF7EA876),
    navActiveBg: Color(0xFFE5F3E1),
    navActiveIcon: Color(0xFF7EA876),
    promptButtonColor: Color(0xFF7EA876),
    timerDialBackground: Color(0xFFCEDDC6),
  );

  // ═════════════════════════════════════════════════════════════════════════
  // ПРЕМИУМ-ТЕМЫ (требуют покупку за Коины)
  // ═════════════════════════════════════════════════════════════════════════

  // ── 5: Полуночная (Midnight) ─────────────────────────────────────────────
  static const midnight = AppTheme(
    index: 5,
    name: 'Полуночная',
    primary: Color(0xFF3B4A75),
    primaryLight: Color(0xFFE5E9F2),
    bgGradient: [Color(0xFFEBEEF7), Color(0xFFF5F7FC)],
    heroGradient: [Color(0xFF3B4A75), Color(0xFF1B1F3A)],
    heroGlassOpacity: 0.22,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF1B1F3A),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFD9DDEA),
    iconDraw: Color(0xFF3B4A75),
    iconMood: Color(0xFF3B4A75),
    iconCalendar: Color(0xFF3B4A75),
    iconPost: Color(0xFF3B4A75),
    navActiveBg: Color(0xFFE5E9F2),
    navActiveIcon: Color(0xFF3B4A75),
    promptButtonColor: Color(0xFF3B4A75),
    timerDialBackground: Color(0xFFC4CCE0),
    isPremium: true,
    price: 30,
  );

  // ── 6: Лавандовая (Lavender) ─────────────────────────────────────────────
  static const lavender = AppTheme(
    index: 6,
    name: 'Лавандовая',
    primary: Color(0xFFB392D4),
    primaryLight: Color(0xFFF5EFFB),
    bgGradient: [Color(0xFFFAF5FF), Color(0xFFFFFCFF)],
    heroGradient: [Color(0xFFD9C4ED), Color(0xFFB392D4)],
    heroGlassOpacity: 0.22,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF8E6FB8),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFE9DDF4),
    iconDraw: Color(0xFFB392D4),
    iconMood: Color(0xFFB392D4),
    iconCalendar: Color(0xFFB392D4),
    iconPost: Color(0xFFB392D4),
    navActiveBg: Color(0xFFF1E8FB),
    navActiveIcon: Color(0xFFB392D4),
    promptButtonColor: Color(0xFFB392D4),
    timerDialBackground: Color(0xFFE0CFEF),
    isPremium: true,
    price: 30,
  );

  // ── 7: Вишнёвая (Cherry) ─────────────────────────────────────────────────
  static const cherry = AppTheme(
    index: 7,
    name: 'Вишнёвая',
    primary: Color(0xFFA03D5C),
    primaryLight: Color(0xFFFBEAEF),
    bgGradient: [Color(0xFFFCF0F3), Color(0xFFFFF8FA)],
    heroGradient: [Color(0xFFC46A87), Color(0xFF7E2A45)],
    heroGlassOpacity: 0.22,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF7E2A45),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFEED9DF),
    iconDraw: Color(0xFFA03D5C),
    iconMood: Color(0xFFA03D5C),
    iconCalendar: Color(0xFFA03D5C),
    iconPost: Color(0xFFA03D5C),
    navActiveBg: Color(0xFFF9E2E8),
    navActiveIcon: Color(0xFFA03D5C),
    promptButtonColor: Color(0xFFA03D5C),
    timerDialBackground: Color(0xFFE2B4C2),
    isPremium: true,
    price: 30,
  );

  // ── 8: Мятная (Mint) ─────────────────────────────────────────────────────
  static const mint = AppTheme(
    index: 8,
    name: 'Мятная',
    primary: Color(0xFF6FBFA3),
    primaryLight: Color(0xFFE6F7F0),
    bgGradient: [Color(0xFFF0FBF6), Color(0xFFFAFEFC)],
    heroGradient: [Color(0xFF9CDCC4), Color(0xFF6FBFA3)],
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF4A9A80),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFD3EEE2),
    iconDraw: Color(0xFF6FBFA3),
    iconMood: Color(0xFF6FBFA3),
    iconCalendar: Color(0xFF6FBFA3),
    iconPost: Color(0xFF6FBFA3),
    navActiveBg: Color(0xFFDFF3EA),
    navActiveIcon: Color(0xFF6FBFA3),
    promptButtonColor: Color(0xFF6FBFA3),
    timerDialBackground: Color(0xFFBEE2D3),
    isPremium: true,
    price: 30,
  );

  // ── 9: Закатная (Sunset) ─────────────────────────────────────────────────
  static const sunset = AppTheme(
    index: 9,
    name: 'Закатная',
    primary: Color(0xFFFF7E5F),
    primaryLight: Color(0xFFFFEBE2),
    bgGradient: [Color(0xFFFFE9D6), Color(0xFFFFF4ED)],
    heroGradient: [Color(0xFFFFB36B), Color(0xFFFF6F61)],
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFFF6F61),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFF3DCCE),
    iconDraw: Color(0xFFFF7E5F),
    iconMood: Color(0xFFFF7E5F),
    iconCalendar: Color(0xFFFF7E5F),
    iconPost: Color(0xFFFF7E5F),
    navActiveBg: Color(0xFFFFE0D2),
    navActiveIcon: Color(0xFFFF7E5F),
    promptButtonColor: Color(0xFFFF7E5F),
    timerDialBackground: Color(0xFFFFC9B5),
    isPremium: true,
    price: 30,
  );

  // ── 10: Монохром (Monochrome) ────────────────────────────────────────────
  static const monochrome = AppTheme(
    index: 10,
    name: 'Монохром',
    primary: Color(0xFF555555),
    primaryLight: Color(0xFFEFEFEF),
    bgGradient: [Color(0xFFF5F5F7), Color(0xFFFCFCFD)],
    heroGradient: [Color(0xFF888888), Color(0xFF3A3A3A)],
    heroGlassOpacity: 0.18,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF3A3A3A),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFE2E2E4),
    iconDraw: Color(0xFF555555),
    iconMood: Color(0xFF555555),
    iconCalendar: Color(0xFF555555),
    iconPost: Color(0xFF555555),
    navActiveBg: Color(0xFFECECEE),
    navActiveIcon: Color(0xFF555555),
    promptButtonColor: Color(0xFF555555),
    timerDialBackground: Color(0xFFCFCFCF),
    isPremium: true,
    price: 30,
  );

  // ── 11: Лесная (Forest) ──────────────────────────────────────────────────
  static const forest = AppTheme(
    index: 11,
    name: 'Лесная',
    primary: Color(0xFF3F6E47),
    primaryLight: Color(0xFFE4EFE5),
    bgGradient: [Color(0xFFEFF5EF), Color(0xFFF8FBF7)],
    heroGradient: [Color(0xFF6FA078), Color(0xFF284C32)],
    heroGlassOpacity: 0.22,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF284C32),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFD4E3D6),
    iconDraw: Color(0xFF3F6E47),
    iconMood: Color(0xFF3F6E47),
    iconCalendar: Color(0xFF3F6E47),
    iconPost: Color(0xFF3F6E47),
    navActiveBg: Color(0xFFDFEBE0),
    navActiveIcon: Color(0xFF3F6E47),
    promptButtonColor: Color(0xFF3F6E47),
    timerDialBackground: Color(0xFFBED3C1),
    isPremium: true,
    price: 30,
  );

  // ── 12: Океан (Ocean) ────────────────────────────────────────────────────
  static const ocean = AppTheme(
    index: 12,
    name: 'Океан',
    primary: Color(0xFF2A7A8C),
    primaryLight: Color(0xFFE1F1F4),
    bgGradient: [Color(0xFFE9F4F7), Color(0xFFF5FAFC)],
    heroGradient: [Color(0xFF5FB3C2), Color(0xFF1F5A6E)],
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF1F5A6E),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFD0E5EA),
    iconDraw: Color(0xFF2A7A8C),
    iconMood: Color(0xFF2A7A8C),
    iconCalendar: Color(0xFF2A7A8C),
    iconPost: Color(0xFF2A7A8C),
    navActiveBg: Color(0xFFDCEEF2),
    navActiveIcon: Color(0xFF2A7A8C),
    promptButtonColor: Color(0xFF2A7A8C),
    timerDialBackground: Color(0xFFB4D7DF),
    isPremium: true,
    price: 30,
  );

  // ── 13: Медовая (Honey / Sunny) ──────────────────────────────────────────
  static const honey = AppTheme(
    index: 13,
    name: 'Медовая',
    primary: Color(0xFFE3A11C), // тёплое золото-мёд
    primaryLight: Color(0xFFFDF3DC),
    bgGradient: [Color(0xFFFFF6E0), Color(0xFFFFFDF5)],
    heroGradient: [Color(0xFFFFD56B), Color(0xFFE3A11C)], // солнце → мёд
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFB57E0E),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFF0E2C2),
    iconDraw: Color(0xFFE3A11C),
    iconMood: Color(0xFFE3A11C),
    iconCalendar: Color(0xFFE3A11C),
    iconPost: Color(0xFFE3A11C),
    navActiveBg: Color(0xFFFCEFCF),
    navActiveIcon: Color(0xFFE3A11C),
    promptButtonColor: Color(0xFFE3A11C),
    timerDialBackground: Color(0xFFFBDD93),
    isPremium: true,
    price: 30,
  );

  // ── 14: Лимонная (Toxic Lemon) ───────────────────────────────────────────
  static const lemon = AppTheme(
    index: 14,
    name: 'Лимонная',
    primary: Color(0xFF7FB800), // сочный токсичный лайм
    primaryLight: Color(0xFFF2FAD9),
    bgGradient: [Color(0xFFF4FBDD), Color(0xFFFCFEF3)],
    heroGradient: [Color(0xFFC2E64B), Color(0xFF7FB800)], // неон-лайм → лайм
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF5E8A00),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFE2EFC0),
    iconDraw: Color(0xFF7FB800),
    iconMood: Color(0xFF7FB800),
    iconCalendar: Color(0xFF7FB800),
    iconPost: Color(0xFF7FB800),
    navActiveBg: Color(0xFFECF7CE),
    navActiveIcon: Color(0xFF7FB800),
    promptButtonColor: Color(0xFF7FB800),
    timerDialBackground: Color(0xFFCBE88C),
    isPremium: true,
    price: 30,
  );

  // ── 15: Песочная (Sand / Beige) ──────────────────────────────────────────
  static const sand = AppTheme(
    index: 15,
    name: 'Песочная',
    primary: Color(0xFFBFA06B), // тёплый песочный
    primaryLight: Color(0xFFF6EFE2),
    bgGradient: [Color(0xFFF7F1E6), Color(0xFFFDFBF6)],
    heroGradient: [Color(0xFFDCC9A4), Color(0xFFBFA06B)],
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF8F7647),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFEBE0CC),
    iconDraw: Color(0xFFBFA06B),
    iconMood: Color(0xFFBFA06B),
    iconCalendar: Color(0xFFBFA06B),
    iconPost: Color(0xFFBFA06B),
    navActiveBg: Color(0xFFF1E7D4),
    navActiveIcon: Color(0xFFBFA06B),
    promptButtonColor: Color(0xFFBFA06B),
    timerDialBackground: Color(0xFFE0CEA8),
    isPremium: true,
    price: 30,
  );

  // ── 16: Северное сияние (Aurora) ─────────────────────────────────────────
  // Акцент — электрик-фиолетовый (полярное небо), hero — фиолетово-зелёная
  // лента сияния. Намеренно отличается от Бирюзовой (чистый cyan).
  static const aurora = AppTheme(
    index: 16,
    name: 'Северное сияние',
    primary: Color(0xFF7C5CFF), // электрик-фиолетовый
    primaryLight: Color(0xFFECE7FF),
    bgGradient: [Color(0xFFF0ECFF), Color(0xFFF5FBFF)], // ночь → рассвет
    heroGradient: [Color(0xFF6A4DE0), Color(0xFF2BE0A0)], // фиолет → неон-зелёное сияние
    heroGlassOpacity: 0.22,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF5B3FD6),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFE1DAF7),
    iconDraw: Color(0xFF7C5CFF),
    iconMood: Color(0xFF7C5CFF),
    iconCalendar: Color(0xFF7C5CFF),
    iconPost: Color(0xFF7C5CFF),
    navActiveBg: Color(0xFFEBE5FF),
    navActiveIcon: Color(0xFF7C5CFF),
    promptButtonColor: Color(0xFF7C5CFF),
    timerDialBackground: Color(0xFFC9BCFF),
    isPremium: true,
    price: 40,
  );

  // ── 17: Бордовая (Bordeaux, шёлк #893439) ────────────────────────────────
  static const bordeaux = AppTheme(
    index: 17,
    name: 'Бордовая',
    primary: Color(0xFF893439), // шелковистый бордо
    primaryLight: Color(0xFFF7E7E8),
    bgGradient: [Color(0xFFFBF0F1), Color(0xFFFFF9FA)],
    heroGradient: [Color(0xFFA8484F), Color(0xFF6E262B)], // шёлк → глубокий бордо
    heroGlassOpacity: 0.22,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF6E262B),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFEBD6D8),
    iconDraw: Color(0xFF893439),
    iconMood: Color(0xFF893439),
    iconCalendar: Color(0xFF893439),
    iconPost: Color(0xFF893439),
    navActiveBg: Color(0xFFF4E1E3),
    navActiveIcon: Color(0xFF893439),
    promptButtonColor: Color(0xFF893439),
    timerDialBackground: Color(0xFFD9A9AD),
    isPremium: true,
    price: 30,
  );

  // ── 18: Бирюзовая (Teal) — чистый cyan, отличается от ocean/mint/aurora ────
  static const teal = AppTheme(
    index: 18,
    name: 'Бирюзовая',
    primary: Color(0xFF0EA5A5), // равновесная cyan-бирюза
    primaryLight: Color(0xFFDCF5F4),
    bgGradient: [Color(0xFFE6F6F5), Color(0xFFF2FBFA)],
    heroGradient: [Color(0xFF46D6D0), Color(0xFF0B7E7E)], // яркий cyan → глубокий teal
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF0A6E6E),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFCBE9E7),
    iconDraw: Color(0xFF0EA5A5),
    iconMood: Color(0xFF0EA5A5),
    iconCalendar: Color(0xFF0EA5A5),
    iconPost: Color(0xFF0EA5A5),
    navActiveBg: Color(0xFFD8F2F0),
    navActiveIcon: Color(0xFF0EA5A5),
    promptButtonColor: Color(0xFF0EA5A5),
    timerDialBackground: Color(0xFF9BDDD9),
    isPremium: true,
    price: 30,
  );

  // ── 19: Нордик (Nord) — скандинавские интерфейсы ─────────────────────────
  static const nord = AppTheme(
    index: 19,
    name: 'Нордик',
    primary: Color(0xFF5E81AC), // Nord frost blue
    primaryLight: Color(0xFFE5EBF2),
    bgGradient: [Color(0xFFECEFF4), Color(0xFFF5F7FA)], // Snow Storm
    heroGradient: [Color(0xFF81A1C1), Color(0xFF3B4252)], // frost → polar night
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF3B4252),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFD8DEE9),
    iconDraw: Color(0xFF5E81AC),
    iconMood: Color(0xFF5E81AC),
    iconCalendar: Color(0xFF5E81AC),
    iconPost: Color(0xFF5E81AC),
    navActiveBg: Color(0xFFE3EAF3),
    navActiveIcon: Color(0xFF5E81AC),
    promptButtonColor: Color(0xFF5E81AC),
    timerDialBackground: Color(0xFFAEC2DA),
    isPremium: true,
    price: 30,
  );

  // ── 20: Угольная бирюза (нейтральный уголь + спокойный тил) ───────────────
  // Тёмная тема, доведённая «под пару»: НЕЙТРАЛЬНО-угольные слои (без прежнего
  // тёплого сепийного подтона, из-за которого фон читался «коричневым») с ВИДИМОЙ
  // лестницей элевации (ΔL*≈8 фон→карточка — слои не сливаются). Акцент — спокойный
  // приглушённый тил вместо яркой розы: мягче на тёмном, без «конфетности».
  // Кремово-нейтральный текст, чёткие рёбра: свечений в приложении больше нет.
  // Задаёт brightness.dark и полный набор тёмных токенов (textPrimary/…/
  // surfaceMuted/divider), которые виджеты читают вместо хардкоженных светлых
  // цветов. Тил — обычный СРЕДНИЙ акцент, поэтому (в отличие от серебра нуара)
  // спокойно работает и как ЗАЛИВКА: fillColor == primary, белый текст поверх
  // читается (та же светлота, что была у розы — паритет сохранён). Будущие тёмные
  // темы (янтарь, лёд) — такие же AppTheme со своим акцентом; для тем с почти-белым
  static const warmRoseDark = AppTheme(
    index: 20,
    name: 'Угольная бирюза',
    // Акцент — приглушённый тил: активная навигация, «сегодня», заливки, иконки,
    // кнопка «Я скучаю». Средней светлоты (≈как роза), чтобы белый текст поверх
    // читался, и контрастный как иконка на тёмном (≈6.5 на карточке).
    primary: Color(0xFF5FB3A9),
    primaryLight: Color(0xFF1B2221), // нейтральный тёмный «light»-фон чипов/контейнеров
    bgGradient: [Color(0xFF141718), Color(0xFF0C0E0F)], // нейтральный почти-чёрный уголь
    // Приподнятый нейтральный графит, матовый — объём даёт слой+ребро, без свечения.
    heroGradient: [Color(0xFF252B2D), Color(0xFF161A1B)],
    heroGlassOpacity: 0.10,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF5FB3A9),
    cardSurface: Color(0xFF1F2426), // поверхность карточки, ΔL*≈8 над фоном — видно
    cardBorder: Color(0xFF343A3C), // чёткое нейтральное ребро вместо ореола
    iconDraw: Color(0xFF5FB3A9),
    iconMood: Color(0xFF5FB3A9),
    iconCalendar: Color(0xFF5FB3A9),
    iconPost: Color(0xFF5FB3A9),
    navActiveBg: Color(0xFF28302F),
    navActiveIcon: Color(0xFF7FC7BC), // тил чуть светлее для активного состояния
    promptButtonColor: Color(0xFF5FB3A9), // «Я скучаю» — тил, белый текст поверх
    timerDialBackground: Color(0xFF28302F), // дорожка таймера / фон ячейки «сегодня»
    isPremium: true,
    price: 30,
    // ── тёмные токены (кремово-нейтральный текст, muted до нормы AA) ──────────
    brightness: Brightness.dark,
    textPrimary: Color(0xFFEEF2F2),
    textSecondary: Color(0xFFA6ADAE),
    textMuted: Color(0xFF889092), // поднят до AA (≈4.75 на карточке)
    // Темнее cardSurface (#1F2426): scaffold-фон экранов темнее карточек
    // (правильная иерархия dark), а поля/чипы на карточке — «утоплены».
    surfaceMuted: Color(0xFF0E1112),
    divider: Color(0xFF343A3C),
  );

  // ── 21: Кофе (эспрессо + карамельный латте) ──────────────────────────────
  // Вторая тёмная тема, НАМЕРЕННО тёплая: глубокие эспрессо-коричневые слои
  // (здесь коричневый — это эстетика кофе, а не случайный подтон) с ВИДИМОЙ
  // лестницей элевации (ΔL*≈8 фон→карточка — слои не сливаются). Акцент —
  // карамельный латте («кофе с молоком»): тёплый, средней светлоты, поэтому
  // белый текст поверх заливок читается (паритет с розой/тилом), и контрастен
  // как иконка на тёмном (≈6.5 на карточке). Кремово-молочный текст, матовые
  // рёбра, никаких свечений. Полный набор тёмных токенов — виджеты
  // читают их вместо хардкоженных светлых цветов.
  static const coffeeDark = AppTheme(
    index: 21,
    name: 'Кофе',
    // Акцент — карамельный латте: активная навигация, «сегодня», заливки, иконки,
    // кнопка «Я скучаю». Средней светлоты (белый текст поверх читается).
    primary: Color(0xFFC79A6B),
    primaryLight: Color(0xFF2A1F18), // тёплый тёмный «light»-фон чипов/контейнеров
    bgGradient: [Color(0xFF1E1512), Color(0xFF110B09)], // глубокий эспрессо
    // Приподнятый мокко, матовый — объём даёт слой+ребро, без свечения.
    heroGradient: [Color(0xFF33251E), Color(0xFF1F1611)],
    heroGlassOpacity: 0.10,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFC79A6B),
    cardSurface: Color(0xFF2A1E19), // поверхность карточки (мокко), ΔL*≈8 над фоном
    cardBorder: Color(0xFF40312A), // чёткое тёплое ребро вместо ореола
    iconDraw: Color(0xFFC79A6B),
    iconMood: Color(0xFFC79A6B),
    iconCalendar: Color(0xFFC79A6B),
    iconPost: Color(0xFFC79A6B),
    navActiveBg: Color(0xFF362822),
    navActiveIcon: Color(0xFFD9B489), // латте чуть светлее для активного состояния
    promptButtonColor: Color(0xFFC79A6B), // «Я скучаю» — латте, белый текст поверх
    timerDialBackground: Color(0xFF362822), // дорожка таймера / фон ячейки «сегодня»
    isPremium: true,
    price: 30,
    // ── тёмные токены (кремово-молочный текст, тёплый подтон, muted до нормы AA) ─
    brightness: Brightness.dark,
    textPrimary: Color(0xFFF3E9E1),
    textSecondary: Color(0xFFC2B0A4),
    textMuted: Color(0xFFA08C7E), // поднят до AA (≈5.1 на карточке)
    // Темнее cardSurface (#2A1E19): scaffold-фон экранов темнее карточек
    // (правильная иерархия dark), а поля/чипы на карточке — «утоплены».
    surfaceMuted: Color(0xFF130D0B),
    divider: Color(0xFF40312A),
  );

  // ── 22: Тёмный лес (хвойный уголь + мшистый шалфей) ──────────────────────
  // Тёмная тема с зелёным подтоном (G — старший канал в базе, читается «лесной»,
  // не нейтральной). Слои — глубокий еловый уголь с видимой лестницей элевации
  // (ΔL*≈8 фон→карточка). Акцент — мшисто-шалфейный зелёный средней светлоты:
  // белый текст поверх заливок читается (паритет с тилом/кофе), контраст как
  // иконка ≈6.2 на карточке. Полный набор тёмных токенов, матовые рёбра.
  static const forestDark = AppTheme(
    index: 22,
    name: 'Тёмный лес',
    primary: Color(0xFF6EAE84),
    primaryLight: Color(0xFF18201B),
    bgGradient: [Color(0xFF0F1611), Color(0xFF080C09)], // глубокий хвойный уголь
    heroGradient: [Color(0xFF232C27), Color(0xFF141A16)],
    heroGlassOpacity: 0.10,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFF6EAE84),
    cardSurface: Color(0xFF19211C), // мшистая поверхность, ΔL*≈8 над фоном
    cardBorder: Color(0xFF2F3A34),
    iconDraw: Color(0xFF6EAE84),
    iconMood: Color(0xFF6EAE84),
    iconCalendar: Color(0xFF6EAE84),
    iconPost: Color(0xFF6EAE84),
    navActiveBg: Color(0xFF26302A),
    navActiveIcon: Color(0xFF8FC7A3), // шалфей чуть светлее для активного
    promptButtonColor: Color(0xFF6EAE84),
    timerDialBackground: Color(0xFF26302A),
    isPremium: true,
    price: 30,
    brightness: Brightness.dark,
    textPrimary: Color(0xFFEAF1EC),
    textSecondary: Color(0xFFAEB8B1),
    textMuted: Color(0xFF8A9A8F), // AA (≈5.5 на карточке)
    surfaceMuted: Color(0xFF0B0F0C),
    divider: Color(0xFF2F3A34),
  );

  // ── 23: Гранат (винный уголь + мягкий красный) ───────────────────────────
  // Тёмная тема тёплого винного семейства (тёмная родня светлой «Бордовой»).
  // Фон — глубокий винный уголь (R — старший канал), лестница элевации ΔL*≈8.
  // Акцент — МЯГКИЙ приглушённый красно-коралловый (не кричащий алый — спокойнее
  // на тёмном): средней светлоты, белый текст поверх читается, контраст как
  // иконка ≈5.6 на карточке. Полный набор тёмных токенов, матовые рёбра.
  static const garnetDark = AppTheme(
    index: 23,
    name: 'Гранат',
    primary: Color(0xFFD67B80),
    primaryLight: Color(0xFF221618),
    bgGradient: [Color(0xFF1A0F10), Color(0xFF0D0708)], // глубокий винный уголь
    heroGradient: [Color(0xFF2E1F20), Color(0xFF1A1213)],
    heroGlassOpacity: 0.10,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFD67B80),
    cardSurface: Color(0xFF241819), // винный мокко, ΔL*≈8 над фоном
    cardBorder: Color(0xFF3A2A2B),
    iconDraw: Color(0xFFD67B80),
    iconMood: Color(0xFFD67B80),
    iconCalendar: Color(0xFFD67B80),
    iconPost: Color(0xFFD67B80),
    navActiveBg: Color(0xFF312223),
    navActiveIcon: Color(0xFFE79EA2), // мягкий красный светлее для активного
    promptButtonColor: Color(0xFFD67B80),
    timerDialBackground: Color(0xFF312223),
    isPremium: true,
    price: 30,
    brightness: Brightness.dark,
    textPrimary: Color(0xFFF2E7E7),
    textSecondary: Color(0xFFC0ABAC),
    textMuted: Color(0xFFA08A8C), // AA (≈5.4 на карточке)
    surfaceMuted: Color(0xFF120C0D),
    divider: Color(0xFF3A2A2B),
  );

  // ── 24: Тёмный мёд (янтарный уголь + глубокое золото) ─────────────────────
  // Тёмная тема тёплого золотого семейства (тёмная родня светлой «Медовой»).
  // Фон — тёмный янтарно-жёлтый уголь (жёлтый подтон, отличим от красно-коричне-
  // вого «Кофе»), лестница элевации ΔL*≈8. Акцент — ГЛУБОКОЕ золото-янтарь: мёд
  // светлый сам по себе, поэтому взят насыщённее/темнее, чтобы белый текст поверх
  // заливок читался (паритет), контраст как иконка ≈6.1 на карточке. Активная
  // иконка — яркий медовый блик. Полный набор тёмных токенов, матовые рёбра.
  static const honeyDark = AppTheme(
    index: 24,
    name: 'Тёмный мёд',
    primary: Color(0xFFC8912E),
    primaryLight: Color(0xFF221B0E),
    bgGradient: [Color(0xFF1B1408), Color(0xFF0E0A05)], // тёмный янтарный уголь
    heroGradient: [Color(0xFF2F2713), Color(0xFF1B160A)],
    heroGlassOpacity: 0.10,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFC8912E),
    cardSurface: Color(0xFF241D10), // медовый мокко, ΔL*≈8 над фоном
    cardBorder: Color(0xFF3A3018),
    iconDraw: Color(0xFFC8912E),
    iconMood: Color(0xFFC8912E),
    iconCalendar: Color(0xFFC8912E),
    iconPost: Color(0xFFC8912E),
    navActiveBg: Color(0xFF302816),
    navActiveIcon: Color(0xFFE3B457), // яркий медовый блик для активного
    promptButtonColor: Color(0xFFC8912E),
    timerDialBackground: Color(0xFF302816),
    isPremium: true,
    price: 30,
    brightness: Brightness.dark,
    textPrimary: Color(0xFFF3ECDF),
    textSecondary: Color(0xFFC4B49B),
    textMuted: Color(0xFF9C8E76), // AA (≈5.3 на карточке)
    surfaceMuted: Color(0xFF100C05),
    divider: Color(0xFF3A3018),
  );

  // ── 25: Хэллоуин (ночь сундука + тыква + сиреневые контуры) ──────────────
  // Цвета сняты со страницы хэллоуинского сундука (`chest_hw`): ночь
  // #1E1729, плашки #2C2238, тыква #F0924A, текст #F3E9F7. Второй цвет —
  // сирень #C3A3EE, он живёт во вторичных ролях схемы. По фону лежат контуры
  // девяти предметов набора одним цветом (макет «Б. Узор», 19.10.2026).
  // Светлой версии нет: палитра помечена `darkOnly`. Активная вкладка — как
  // у прочих тёмных тем: тонированная пилюля и светлый значок, иначе
  // «сочно» и «точь-в-точь» топили бы тёмный значок в заливке.
  static const halloween = AppTheme(
    index: 25,
    name: 'Хэллоуин',
    primary: Color(0xFFF0924A),
    primaryLight: Color(0xFF3C2B39),
    bgGradient: [Color(0xFF1E1729), Color(0xFF1E1729)],
    bgPattern: ThemePattern(
      asset: 'assets/images/themes/halloween_pattern.png',
      // Сирень #8E77AA при 36%: контур виден, а подписи на нём читаются.
      tint: Color(0x5C8E77AA),
    ),
    heroGradient: [Color(0xFF382B47), Color(0xFF2C2238)],
    heroGlassOpacity: 0.10,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFF0924A),
    cardSurface: Color(0xFF2C2238),
    cardBorder: Color(0xFF433554),
    iconDraw: Color(0xFFF0924A),
    iconMood: Color(0xFFF0924A),
    iconCalendar: Color(0xFFF0924A),
    iconPost: Color(0xFFF0924A),
    navActiveBg: Color(0xFF3A2C4A),
    navActiveIcon: Color(0xFFFFB878),
    promptButtonColor: Color(0xFFF0924A),
    timerDialBackground: Color(0xFF3A2C4A),
    // Не продаётся: бесплатна всем, кто застал Хэллоуин (`PaletteSeason`).
    brightness: Brightness.dark,
    scheme: _halloweenScheme,
    textPrimary: Color(0xFFF3E9F7),
    textSecondary: Color(0xFFBFAFCC),
    textMuted: Color(0xFFA08DB3), // AA (≈5 на карточке)
    surfaceMuted: Color(0xFF18121F),
    divider: Color(0xFF433554),
  );

  /// Схема «Хэллоуина» руками: поверхности — ночь сундука, вторичные роли —
  /// сирень, третичные — свеча. Акцентные роли `_juiced` подменит своими.
  static const _halloweenScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFF0924A),
    onPrimary: Color(0xFF2A1A0E),
    primaryContainer: Color(0xFF3C2B39),
    onPrimaryContainer: Color(0xFFF0924A),
    secondary: Color(0xFFC3A3EE),
    onSecondary: Color(0xFF2A1840),
    secondaryContainer: Color(0xFF4B3A63),
    onSecondaryContainer: Color(0xFFEBDDFF),
    tertiary: Color(0xFFEFC56A),
    onTertiary: Color(0xFF2B2108),
    tertiaryContainer: Color(0xFF4A3A1C),
    onTertiaryContainer: Color(0xFFFCE6B8),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF1E1729),
    onSurface: Color(0xFFF3E9F7),
    onSurfaceVariant: Color(0xFFBFAFCC),
    surfaceDim: Color(0xFF1E1729),
    surfaceBright: Color(0xFF443756),
    surfaceContainerLowest: Color(0xFF18121F),
    surfaceContainerLow: Color(0xFF251D30),
    surfaceContainer: Color(0xFF2C2238),
    surfaceContainerHigh: Color(0xFF382B47),
    surfaceContainerHighest: Color(0xFF433554),
    outline: Color(0xFF8E77AA),
    outlineVariant: Color(0xFF4D4060),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFF3E9F7),
    onInverseSurface: Color(0xFF2C2238),
    inversePrimary: Color(0xFF9A4F12),
    surfaceTint: Color(0xFFC3A3EE),
  );

  // ── 26: Уютная осень (терракота, мох, сливочный фон, листопад) ───────────
  // Цвета — с одобренного макета темы (31.10.2026, вариант «Б. Листопад»):
  // светлая — сливочный фон #FBF1E5, плашки #FFF8F0, терракота #C9603F, мох
  // #7E9461, текст #3B2A21; тёмная — печёная глина на тёплом угле: фон
  // #211915, плашки #2E231D, терракота #E58A63, мох #A3B884. Мох живёт во
  // вторичных ролях схемы. За интерфейсом медленно падают листья.
  // Не продаётся: открыта всем в ноябре и остаётся у тех, кто её застал
  // (`PaletteSeason`, решение владельца 08.11.2026).
  static const _autumnLeaves = [
    'assets/images/themes/autumn_leaf_red.webp',
    'assets/images/themes/autumn_leaf_yellow.webp',
    'assets/images/themes/autumn_leaf_orange.webp',
    'assets/images/themes/autumn_leaf_brown.webp',
  ];

  static const autumn = AppTheme(
    index: 26,
    name: 'Уютная осень',
    primary: Color(0xFFC9603F),
    primaryLight: Color(0xFFF7DDCC),
    bgGradient: [Color(0xFFFBF1E5), Color(0xFFFBF1E5)],
    bgLeaves: ThemeLeaves(assets: _autumnLeaves, opacity: 0.85),
    heroGradient: [Color(0xFFD9775A), Color(0xFFC9603F)],
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFC9603F),
    cardSurface: Color(0xFFFFF8F0),
    cardBorder: Color(0xFFE8D3BF),
    iconDraw: Color(0xFFC9603F),
    iconMood: Color(0xFFC9603F),
    iconCalendar: Color(0xFFC9603F),
    iconPost: Color(0xFFC9603F),
    navActiveBg: Color(0xFFF2E1CD),
    navActiveIcon: Color(0xFFC9603F),
    promptButtonColor: Color(0xFFC9603F),
    // На ступень темнее плашек: #F2E1CD на сливочном фоне сливался (1.145).
    timerDialBackground: Color(0xFFEBD6BF),
    scheme: _autumnScheme,
    textPrimary: Color(0xFF3B2A21),
    textSecondary: Color(0xFF8A6D5C),
    textMuted: Color(0xFF8A6D5C),
    // Тёплый нейтральный фон второстепенных экранов: был `#F2E1CD`, ровно
    // `surfaceContainerHigh`, и элементы на нём пропадали, как у «Нового года».
    surfaceMuted: Color(0xFFF2EEE8),
    divider: Color(0xFFD9BFA7),
  );

  static const autumnDark = AppTheme(
    index: 26,
    name: 'Уютная осень',
    primary: Color(0xFFE58A63),
    primaryLight: Color(0xFF4A3125),
    bgGradient: [Color(0xFF211915), Color(0xFF211915)],
    bgLeaves: ThemeLeaves(assets: _autumnLeaves, opacity: 0.7),
    heroGradient: [Color(0xFF3A2C24), Color(0xFF2E231D)],
    heroGlassOpacity: 0.10,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFE58A63),
    cardSurface: Color(0xFF2E231D),
    cardBorder: Color(0xFF45362D),
    iconDraw: Color(0xFFE58A63),
    iconMood: Color(0xFFE58A63),
    iconCalendar: Color(0xFFE58A63),
    iconPost: Color(0xFFE58A63),
    navActiveBg: Color(0xFF3A2C24),
    navActiveIcon: Color(0xFFF2A784),
    promptButtonColor: Color(0xFFE58A63),
    timerDialBackground: Color(0xFF3A2C24),
    brightness: Brightness.dark,
    scheme: _autumnDarkScheme,
    textPrimary: Color(0xFFF6E9DE),
    textSecondary: Color(0xFFC4AE9E),
    textMuted: Color(0xFFAD9686), // AA (≈5 на карточке)
    surfaceMuted: Color(0xFF1A130F),
    divider: Color(0xFF45362D),
  );

  /// Схемы «Уютной осени» руками: поверхности — сливочные (или тёплый уголь),
  /// вторичные роли — мох, третичные — жёлудь. Из терракотового сида
  /// поверхности вышли бы розоватыми, а мох потерялся бы совсем.
  static const _autumnScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFFC9603F),
    onPrimary: Color(0xFFFFF6EE),
    primaryContainer: Color(0xFFF7DDCC),
    onPrimaryContainer: Color(0xFF6B2A15),
    secondary: Color(0xFF7E9461),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFE2EAD3),
    onSecondaryContainer: Color(0xFF2E3B1F),
    tertiary: Color(0xFF9C6533),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFF3DFC8),
    onTertiaryContainer: Color(0xFF3E2410),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF410002),
    surface: Color(0xFFFBF1E5),
    onSurface: Color(0xFF3B2A21),
    onSurfaceVariant: Color(0xFF8A6D5C),
    surfaceDim: Color(0xFFE9DCCD),
    surfaceBright: Color(0xFFFFF8F0),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFFFF8F0),
    surfaceContainer: Color(0xFFF8EADB),
    surfaceContainerHigh: Color(0xFFF2E1CD),
    surfaceContainerHighest: Color(0xFFEBD6BF),
    outline: Color(0xFFA88B77),
    outlineVariant: Color(0xFFD9BFA7),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF3B2A21),
    onInverseSurface: Color(0xFFFBF1E5),
    inversePrimary: Color(0xFFF2A784),
    surfaceTint: Color(0xFFC9603F),
  );

  static const _autumnDarkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFE58A63),
    onPrimary: Color(0xFF2A140A),
    primaryContainer: Color(0xFF4A3125),
    onPrimaryContainer: Color(0xFFE58A63),
    secondary: Color(0xFFA3B884),
    onSecondary: Color(0xFF1E2A12),
    secondaryContainer: Color(0xFF384529),
    onSecondaryContainer: Color(0xFFDDE9C9),
    tertiary: Color(0xFFD9A06B),
    onTertiary: Color(0xFF2E1A08),
    tertiaryContainer: Color(0xFF4A3420),
    onTertiaryContainer: Color(0xFFF6DDC0),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF211915),
    onSurface: Color(0xFFF6E9DE),
    onSurfaceVariant: Color(0xFFC4AE9E),
    surfaceDim: Color(0xFF211915),
    surfaceBright: Color(0xFF45362D),
    surfaceContainerLowest: Color(0xFF1A130F),
    surfaceContainerLow: Color(0xFF281F1A),
    surfaceContainer: Color(0xFF2E231D),
    surfaceContainerHigh: Color(0xFF3A2C24),
    surfaceContainerHighest: Color(0xFF45362D),
    outline: Color(0xFF9C8474),
    outlineVariant: Color(0xFF5C4638),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFF6E9DE),
    onInverseSurface: Color(0xFF2E231D),
    inversePrimary: Color(0xFFA8492C),
    surfaceTint: Color(0xFFE58A63),
  );

  // ── 27: Новый год (красный и белый / ночь зимнего сундука, снегопад) ─────
  // Макет 27.11.2026, выбор владельца: тёмная — цвета зимнего экрана сундука
  // (запись chest_winter, data.palette: фон #16203A, плашки #1F2B4A, красный
  // #D8413B), второй цвет ледяной #9DB8F0; светлая — красный и белый: фон
  // #FCF0EF, плашки белые, второй цвет ночной синий #1F2B4A. За интерфейсом
  // идёт снег, изредка падают снежки — их ловят и бросают партнёру.
  // Не продаётся: открыта всем с 1 декабря по 15 января и остаётся у тех,
  // кто её застал (как «Уютная осень»).
  static const newYear = AppTheme(
    index: 27,
    name: 'Новый год',
    primary: Color(0xFFD8413B),
    primaryLight: Color(0xFFF9D9D6),
    bgGradient: [Color(0xFFFCF0EF), Color(0xFFFCF0EF)],
    bgSnow: ThemeSnow(rim: Color(0x4DD8413B)),
    heroGradient: [Color(0xFFE2564F), Color(0xFFD8413B)],
    heroGlassOpacity: 0.20,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFD8413B),
    cardSurface: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFF0D2CF),
    iconDraw: Color(0xFFD8413B),
    iconMood: Color(0xFFD8413B),
    iconCalendar: Color(0xFFD8413B),
    iconPost: Color(0xFFD8413B),
    navActiveBg: Color(0xFFF6DCDA),
    navActiveIcon: Color(0xFFD8413B),
    promptButtonColor: Color(0xFFD8413B),
    // На ступень темнее плашек: белый круг на розово-белом фоне сливался бы.
    timerDialBackground: Color(0xFFF2D3D0),
    scheme: _newYearScheme,
    textPrimary: Color(0xFF2B1517),
    textSecondary: Color(0xFF7C5759),
    textMuted: Color(0xFF7C5759),
    // Фон второстепенных экранов — нейтральный, как у обычных палитр: был
    // `#F6DCDA`, ровно `surfaceContainerHigh`, и карточки, клетки календаря и
    // кнопки на нём пропадали (владелец 29.11.2026: «почти у всех элементов
    // нет фона»). Сторож — screen_background_contrast_test.dart.
    surfaceMuted: Color(0xFFF2F2F4),
    divider: Color(0xFFEBC9C6),
  );

  static const newYearDark = AppTheme(
    index: 27,
    name: 'Новый год',
    primary: Color(0xFFD8413B),
    primaryLight: Color(0xFF4A2533),
    bgGradient: [Color(0xFF16203A), Color(0xFF16203A)],
    bgSnow: ThemeSnow(),
    heroGradient: [Color(0xFF27355A), Color(0xFF1F2B4A)],
    heroGlassOpacity: 0.10,
    heroToggleBorder: true,
    heroToggleSelectedColor: Color(0xFFD8413B),
    cardSurface: Color(0xFF1F2B4A),
    cardBorder: Color(0xFF33426B),
    iconDraw: Color(0xFFF07A72),
    iconMood: Color(0xFFF07A72),
    iconCalendar: Color(0xFFF07A72),
    iconPost: Color(0xFFF07A72),
    navActiveBg: Color(0xFF27355A),
    navActiveIcon: Color(0xFFF07A72),
    promptButtonColor: Color(0xFFD8413B),
    timerDialBackground: Color(0xFF27355A),
    brightness: Brightness.dark,
    scheme: _newYearDarkScheme,
    textPrimary: Color(0xFFF2F6FF),
    textSecondary: Color(0xFFAEBBD9),
    textMuted: Color(0xFF9AA8C7),
    surfaceMuted: Color(0xFF111A30),
    divider: Color(0xFF33426B),
  );

  /// Схемы «Нового года» руками: из красного сида поверхности вышли бы
  /// розоватыми, а ночной синий зимнего сундука не получился бы вовсе.
  /// Вторичные роли — синий (светлая) и ледяной (тёмная), третичные — ель.
  static const _newYearScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFFD8413B),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFF9D9D6),
    onPrimaryContainer: Color(0xFF6E1612),
    secondary: Color(0xFF1F2B4A),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFDCE3F2),
    onSecondaryContainer: Color(0xFF14213D),
    tertiary: Color(0xFF3F7D5C),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFD6EBDD),
    onTertiaryContainer: Color(0xFF12301F),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF410002),
    surface: Color(0xFFFCF0EF),
    onSurface: Color(0xFF2B1517),
    onSurfaceVariant: Color(0xFF7C5759),
    surfaceDim: Color(0xFFEBDCDA),
    surfaceBright: Color(0xFFFFFFFF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFFFF8F7),
    surfaceContainer: Color(0xFFFAE7E5),
    surfaceContainerHigh: Color(0xFFF6DCDA),
    surfaceContainerHighest: Color(0xFFF2D3D0),
    outline: Color(0xFFA9807F),
    outlineVariant: Color(0xFFEBC9C6),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF2B1517),
    onInverseSurface: Color(0xFFFCF0EF),
    inversePrimary: Color(0xFFFFB4AC),
    surfaceTint: Color(0xFFD8413B),
  );

  static const _newYearDarkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFD8413B),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFF4A2533),
    onPrimaryContainer: Color(0xFFFFB4AC),
    secondary: Color(0xFF9DB8F0),
    onSecondary: Color(0xFF14213D),
    secondaryContainer: Color(0xFF2C3B63),
    onSecondaryContainer: Color(0xFFDCE6FF),
    tertiary: Color(0xFF8FD1A8),
    onTertiary: Color(0xFF0E2A1B),
    tertiaryContainer: Color(0xFF24463A),
    onTertiaryContainer: Color(0xFFCBEFD9),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF16203A),
    onSurface: Color(0xFFF2F6FF),
    onSurfaceVariant: Color(0xFFAEBBD9),
    surfaceDim: Color(0xFF16203A),
    surfaceBright: Color(0xFF30406A),
    surfaceContainerLowest: Color(0xFF111A30),
    surfaceContainerLow: Color(0xFF1A2541),
    surfaceContainer: Color(0xFF1F2B4A),
    surfaceContainerHigh: Color(0xFF27355A),
    surfaceContainerHighest: Color(0xFF30406A),
    outline: Color(0xFF7F8FB3),
    outlineVariant: Color(0xFF33426B),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFF2F6FF),
    onInverseSurface: Color(0xFF1F2B4A),
    inversePrimary: Color(0xFFA8302B),
    surfaceTint: Color(0xFFD8413B),
  );

  /// Тёмная пара ручной темы с тем же номером. У «Уютной осени» и «Нового
  /// года» обе версии нарисованы руками, а в [all] на номер помещается одна.
  static const Map<int, AppTheme> darkPairs = {26: autumnDark, 27: newYearDark};

  // ── Список всех тем (порядок = индекс) ───────────────────────────────────
  static const List<AppTheme> all = [
    pink,
    purple,
    blue,
    orange,
    green,
    midnight,
    lavender,
    cherry,
    mint,
    sunset,
    monochrome,
    forest,
    ocean,
    honey,
    lemon,
    sand,
    aurora,
    bordeaux,
    teal,
    nord,
    warmRoseDark, // 20 — тёмная тема (нейтральный уголь + спокойный тил)
    coffeeDark, // 21 — тёмная тема (эспрессо + карамельный латте)
    forestDark, // 22 — тёмная тема (хвойный уголь + мшистый шалфей)
    garnetDark, // 23 — тёмная тема (винный уголь + мягкий красный)
    honeyDark, // 24 — тёмная тема (янтарный уголь + глубокое золото)
    halloween, // 25 — ночь хэллоуинского сундука с узором, только тёмная
    autumn, // 26 — «Уютная осень», листопад; тёмная пара в [darkPairs]
    newYear, // 27 — «Новый год», снегопад со снежками; тёмная пара в [darkPairs]
  ];

  /// Найти тему по индексу; при выходе за границы — возвращает [pink]
  static AppTheme byIndex(int index) {
    if (index >= 0 && index < all.length) return all[index];
    return pink;
  }

  /// Читаемый цвет переднего плана (текст/иконка) ПОВЕРХ акцентного фона
  /// [background]. Тёмный на светлых поверхностях, белый на тёмных/насыщенных.
  ///
  /// Нужен, чтобы паттерн «белый текст на акценте» не исчезал, когда сам акцент
  /// светлый — это характерно для тёмных тем, где `navActiveIcon`/`primary`
  /// намеренно почти белые (светлое-на-тёмном). Порог 0.6 подобран так, что все
  /// средне-тональные акценты 20 светлых тем (макс. яркость ≈0.45) остаются с
  /// белым текстом — прежний вид не меняется, — а почти-белые акценты тёмных тем
  /// получают тёмный текст. Работает для любых будущих тем без правок виджетов.
  /// Что писать ПОВЕРХ заливки: белое или тёмное.
  ///
  /// Считает настоящий контраст по WCAG, а не яркость с порогом. Порог 0.6
  /// врал ровно там, где заливка стала сочной: на персике `#FF9782` яркость
  /// 0.45, то есть «тёмный фон» — и надпись выходила белой при контрасте 1.9.
  /// Та же ошибка уже ловилась в пузырях чата, лечится тем же способом
  /// (`readable_text.dart`).
  /// В светлых темах поверх цветного пишем БЕЛЫМ.
  ///
  /// Решение заказчика от 11 августа 2026: чёрные подписи на персиковой,
  /// закатной и розовой заливке выглядели дёшево. По контрасту белый там
  /// слабее (2,4–3,2 против 5,8–7,4 у чёрного), и автоподбор выбирал чёрный —
  /// поэтому правило теперь задано прямо, а не считается.
  ///
  /// Чёрный остаётся на совсем светлых заливках: светлота 0,41 и выше — это
  /// тон 70 по HCT (мятная 72, медовая 71), там белым не разобрать даже
  /// вывеску. Считаем яркостью, чтобы не тащить сюда цветовую библиотеку.
  ///
  /// Тёмные темы работают как раньше, по контрасту: их заливки — пастель тона
  /// 80, белый по ним даёт 1,7 и пропадает начисто.
  static Color onColor(Color background, {Brightness? mode}) {
    if (mode == Brightness.light && background.computeLuminance() < 0.407) {
      return const Color(0xFFFFFFFF);
    }
    return readableTextOn(background);
  }
}
