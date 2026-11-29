/// Отметки сезонов: «человек заходил в приложение в этот сезон» (`ny2026` —
/// декабрь 2026). Ставит сервер (`pocketbase/season_keep_mark.py`) в поле
/// профиля `users.season_keep` строкой через запятую. По ним после сезона
/// остаются сезонная тема и заставка (владелец 29.11.2026: новогодние — у тех,
/// кто заходил в декабре).
library;

/// Ключ prefs, где телефон держит отметки из профиля: заставка при запуске
/// читает их до `runApp`, без сети.
const String kSeasonKeepPref = 'season_keep';

/// Разбор поля профиля. null — поля нет (профиль не приезжал или сервер его
/// ещё не знает): отметок не знаем. Пустая строка — отметок нет.
Set<String>? seasonMarksFrom(Object? raw) {
  if (raw == null) return null;
  final items = raw is List ? raw.map((e) => '$e') : '$raw'.split(',');
  return {
    for (final item in items)
      if (item.trim().isNotEmpty) item.trim(),
  };
}
