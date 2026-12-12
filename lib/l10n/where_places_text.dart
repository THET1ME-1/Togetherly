import '../dict_strings.dart' show trKey;
import '../services/locale_service.dart';

/// Форма числа для ключей `wp.<что>One/Few/Many`: русский и украинский —
/// три формы, португальский и французский — 0 и 1 в единственном, остальные
/// — 1 в единственном.
String wpForm(String lang, int n) {
  switch (lang) {
    case 'ru':
    case 'uk':
      final d = n % 10, h = n % 100;
      if (d == 1 && h != 11) return 'One';
      if (d >= 2 && d <= 4 && (h < 12 || h > 14)) return 'Few';
      return 'Many';
    case 'pt':
    case 'fr':
      return n <= 1 ? 'One' : 'Many';
    default:
      return n == 1 ? 'One' : 'Many';
  }
}

/// «12 мест», «5 стран», «9 воспоминаний» на языке приложения. [what] —
/// `places`, `countries`, `memories`.
String wpCount(String what, int n) =>
    trKey('wp.$what${wpForm(LocaleService.instance.language.code, n)}').replaceAll('{n}', '$n');
