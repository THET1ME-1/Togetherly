import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/ailment.dart';
import 'package:love_app/models/custom_theme.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/theme_scope.dart';
import 'package:love_app/widgets/home/partner_ailment_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Плашка «партнёру нездоровится» на главной (вариант «Б. Заголовок и чипы»).
Widget _banner(List<String> ids, {int palette = 27, Brightness b = Brightness.light, double textScale = 1.0, String gender = 'female'}) {
  final t = buildAppTheme(paletteFor(palette, const []), b);
  final list = orderAilments(ids);
  final now = DateTime(2026, 12, 16, 12);
  return MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: ThemeScope(
      theme: t,
      child: MaterialApp(
        home: Scaffold(
          backgroundColor: t.bgGradient.first,
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Align(
              alignment: Alignment.topCenter,
              child: PartnerAilmentBanner(
                name: 'Аня',
                gender: gender,
                entries: [for (final a in list) AilmentEntry(id: a.id, label: a.localizedLabel, emoji: a.emoji)],
                updatedAt: now.subtract(const Duration(hours: 2)),
                now: now,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLanguage(AppLanguage.ru);
  });

  Future<void> size(WidgetTester tester, double w) async {
    tester.view.physicalSize = Size(w, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('заголовок по полу, время и чип на каждое состояние', (tester) async {
    await size(tester, 390);
    await tester.pumpWidget(_banner(['headache', 'throat']));
    await tester.pump();
    expect(find.text('Аня приболела'), findsOneWidget);
    expect(find.text(LocaleService.current.hoursAgo(2)), findsOneWidget);
    expect(find.byKey(const Key('partner-ailment-headache')), findsOneWidget);
    expect(find.byKey(const Key('partner-ailment-throat')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final b in Brightness.values) {
    testWidgets('320 точек, шрифт 1,3, пять состояний, ${b.name}: без переполнения', (tester) async {
      await size(tester, 320);
      await tester.pumpWidget(_banner(
        ['fever', 'cold', 'cough', 'throat', 'headache'],
        b: b,
        textScale: 1.3,
        gender: '',
      ));
      await tester.pump();
      expect(find.text('Аня приболел(а)'), findsOneWidget);
      for (final id in ['fever', 'cold', 'cough', 'throat', 'headache']) {
        expect(find.byKey(Key('partner-ailment-$id')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('без состояний плашки нет', (tester) async {
    await size(tester, 390);
    await tester.pumpWidget(_banner(const []));
    await tester.pump();
    expect(find.textContaining('Аня'), findsNothing);
  });
}
