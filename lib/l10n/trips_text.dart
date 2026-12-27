import '../dict_strings.dart' show trKey;
import '../models/trip.dart';
import '../services/locale_service.dart';
import 'trip_months.dart';
import 'xmas_text.dart' show xtPluralForm;

String get _lang => LocaleService.instance.language.code;

/// Строка журнала с подстановкой `{имя}`.
String tr(String key, [Map<String, Object> args = const {}]) {
  var s = trKey('tr.$key');
  args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
  return s;
}

/// Строка с числом: `visits`, `days`, `mem`. Число от слова не отрывается
/// переносом строки.
String trCount(String base, int n) =>
    tr('$base.${xtPluralForm(n, _lang)}', {'n': n}).replaceFirst('$n ', '$n\u00A0');

/// «3-я поездка», «3rd trip».
String tripNth(int n) => tr('nth', {'o': tripOrdinal(n)});

String tripOrdinal(int n) => switch (_lang) {
      'ru' => '$n-я',
      'uk' => '$n-а',
      'en' => '$n${n % 100 >= 11 && n % 100 <= 13 ? 'th' : switch (n % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' }}',
      'fr' => n == 1 ? '1er' : '${n}e',
      'pt' => '$nª',
      'it' || 'es' => '$nº',
      'de' => '$n.',
      _ => '$n',
    };

List<List<String>> get _months => kTripMonths[_lang] ?? kTripMonths['en']!;

/// «Декабрь 2026» — заголовок календаря.
String monthTitle(int year, int month) =>
    _lang == 'zh' ? '$year年$month月' : '${_months[2][month - 1]} $year';

/// «Дек» — плитка месяца.
String monthTile(int month) {
  if (_lang == 'zh') return '$month月';
  final s = _months[2][month - 1];
  return s.length <= 4 ? s : s.substring(0, 3);
}

/// «дек» — подпись под числом.
String monthShort(int month) => _lang == 'zh' ? '$month月' : _months[1][month - 1];

/// «3 мая», на штемпеле.
String dayStampText(DateTime d) => switch (_lang) {
      'en' => '${monthShort(d.month)} ${d.day}',
      'zh' => '${d.month}.${d.day}',
      'de' => '${d.day}. ${monthShort(d.month)}',
      _ => '${d.day} ${monthShort(d.month)}',
    };

/// Даты поездки: «3–9 мая 2024», «28 дек – 2 янв 2026», «Май 2024», «2019».
/// Пусто — дат нет.
String tripRange(Trip t, {bool short = false}) => t.start == null ? '' : rangeText(t.exact, t.start!, t.end!, short: short);

String rangeText(TripExact exact, DateTime a, DateTime b, {bool short = false}) {
  if (exact == TripExact.year) return '${a.year}';
  if (exact == TripExact.month) return monthTitle(a.year, a.month);
  final m = _months[short ? 1 : 0];
  String mo(DateTime d) => m[d.month - 1];
  final one = a == b, sameMonth = a.year == b.year && a.month == b.month, sameYear = a.year == b.year;
  switch (_lang) {
    case 'zh':
      final head = '${a.year}年${a.month}月${a.day}日';
      if (one) return head;
      return '$head–${sameYear ? '' : '${b.year}年'}${sameMonth ? '' : '${b.month}月'}${b.day}日';
    case 'en':
      if (one) return '${mo(a)} ${a.day}, ${a.year}';
      if (sameMonth) return '${mo(a)} ${a.day}–${b.day}, ${b.year}';
      return '${mo(a)} ${a.day}${sameYear || short ? '' : ', ${a.year}'} – ${mo(b)} ${b.day}, ${b.year}';
    default:
      final dot = _lang == 'de' ? '.' : '';
      final of = !short && (_lang == 'es' || _lang == 'pt') ? ' de ' : ' ';
      String full(DateTime d, {required bool year}) => '${d.day}$dot$of${mo(d)}${year ? '$of${d.year}' : ''}';
      if (one) return full(a, year: true);
      if (sameMonth) return '${a.day}$dot–${full(b, year: true)}';
      return '${full(a, year: !sameYear && !short)} – ${full(b, year: true)}';
  }
}
