import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/l10n/trips_text.dart';
import 'package:love_app/models/trip.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final a = DateTime.utc(2024, 5, 3), b = DateTime.utc(2024, 5, 9), c = DateTime.utc(2025, 12, 28), d = DateTime.utc(2026, 1, 2);
  String r(DateTime x, DateTime y, {bool short = false}) => rangeText(TripExact.day, x, y, short: short);

  test('даты и номера на каждом языке', () async {
    final want = {
      AppLanguage.ru: ['3 мая 2024', '3–9 мая 2024', '28 декабря 2025 – 2 января 2026', '3-я поездка', 'Май 2024'],
      AppLanguage.en: ['May 3, 2024', 'May 3–9, 2024', 'December 28, 2025 – January 2, 2026', '3rd trip', 'May 2024'],
      AppLanguage.de: ['3. Mai 2024', '3.–9. Mai 2024', '28. Dezember 2025 – 2. Januar 2026', '3. Reise', 'Mai 2024'],
      AppLanguage.es: ['3 de mayo de 2024', '3–9 de mayo de 2024', '28 de diciembre de 2025 – 2 de enero de 2026', '3º viaje', 'Mayo 2024'],
      AppLanguage.fr: ['3 mai 2024', '3–9 mai 2024', '28 décembre 2025 – 2 janvier 2026', '3e voyage', 'Mai 2024'],
      AppLanguage.zh: ['2024年5月3日', '2024年5月3日–9日', '2025年12月28日–2026年1月2日', '第 3 次旅行', '2024年5月'],
      AppLanguage.uk: ['3 травня 2024', '3–9 травня 2024', '28 грудня 2025 – 2 січня 2026', '3-а поїздка', 'Травень 2024'],
    };
    for (final e in want.entries) {
      await LocaleService.instance.setLanguage(e.key);
      expect([r(a, a), r(a, b), r(c, d), tripNth(3), monthTitle(2024, 5)], e.value, reason: e.key.name);
    }
    await LocaleService.instance.setLanguage(AppLanguage.ru);
    expect(r(c, d, short: true), '28 дек – 2 янв 2026');
    expect([for (final n in [1, 3, 11, 21]) trCount('visits', n)], ['1\u00A0поездка', '3\u00A0поездки', '11\u00A0поездок', '21\u00A0поездка']);
    expect(tripRange(const Trip(id: 'x', code: 'ROU')), '');
  });
}
