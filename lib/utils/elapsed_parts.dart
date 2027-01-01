/// Сколько прошло между двумя моментами: годы, месяцы, дни и часы вместе.
///
/// Дни и часы обязаны идти от одного начала. Круг таймера брал дни по клеткам
/// календаря, а часы — от минуты старта: с 1 сентября 20:00 в час ночи 12-го
/// он показывал «11 дней 5 часов» вместо «10 дней 5 часов», и день прибавлялся
/// в полночь, не дождавшись 24 часов (отзыв в App Store 12.12.2026). То же
/// правило на Android — `ElapsedParts.kt`, на iPhone — `TimeMath.breakdown`.
///
/// Часы берутся по циферблату, а не делением миллисекунд: после перевода часов
/// деление расходилось с днями на час.
typedef ElapsedParts = ({int years, int months, int days, int hours, int minutes, int seconds});

ElapsedParts elapsedParts(DateTime from, DateTime to) {
  if (!to.isAfter(from)) {
    return (years: 0, months: 0, days: 0, hours: 0, minutes: 0, seconds: 0);
  }
  var years = to.year - from.year;
  var months = to.month - from.month;
  var days = to.day - from.day;
  var seconds = _secondOfDay(to) - _secondOfDay(from);
  if (seconds < 0) {
    seconds += 24 * 3600;
    days--;
  }
  if (days < 0) {
    months--;
    // Нулевой день месяца — последний день предыдущего. С 31 января по 1 марта
    // февраля не хватает, чтобы занять: остаток дней — ноль, не минус.
    days += DateTime(to.year, to.month, 0).day;
    if (days < 0) days = 0;
  }
  if (months < 0) {
    years--;
    months += 12;
  }
  return (
    years: years,
    months: months,
    days: days,
    hours: seconds ~/ 3600,
    minutes: seconds ~/ 60 % 60,
    seconds: seconds % 60,
  );
}

int _secondOfDay(DateTime d) => d.hour * 3600 + d.minute * 60 + d.second;
