import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/dict_strings.dart';
import 'package:love_app/models/ailment.dart';
import 'package:love_app/models/mood_entry.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/screens/home/widgets/mood_picker_dialog.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/theme/theme_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Раскладка листа настроения на узком экране: подписи в пять колонок не должны
/// переполнять ячейку, иначе нижний ряд начнёт резаться, как было в старой сетке.
Widget _sheet({
  bool ailmentTab = true,
  bool onAilment = false,
  List<String> current = const ['cold'],
  Future<void> Function(List<Ailment>)? onSave,
  Future<void> Function()? onClear,
  double textScale = 1.0,
  Size size = const Size(360, 760),
}) {
  final t = buildAppTheme(kPalettes[1], Brightness.light);
  return MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: ThemeScope(
        theme: t,
        child: MaterialApp(
          theme: ProfileTheme.themeFor(t),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                height: 620,
                child: MoodPickerSheet(
                  scrollController: ScrollController(),
                  currentEmoji: MoodOption.all[1].imagePath,
                  primary: t.primary,
                  title: 'Как вы себя чувствуете?',
                  subtitle: 'Партнёр увидит ваше настроение',
                  onSelect: (_) {},
                  onClear: () async {},
                  showAilmentTab: ailmentTab,
                  ailmentOnly: onAilment,
                  currentAilmentIds: current,
                  onSaveAilments: onSave ?? (_) async {},
                  onClearAilment: onClear ?? () async {},
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('сетка настроений рисуется без переполнения', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_sheet());
    await tester.pump();

    final s = LocaleService.current;
    expect(find.text(s.moodBandBright), findsOneWidget);
    expect(find.text(s.moodBandEven), findsOneWidget);
    expect(find.text(s.clearMood), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('вкладка самочувствия показывает чипы', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_sheet(ailmentTab: false, onAilment: true));
    await tester.pump();

    final s = LocaleService.current;
    expect(find.text(kAilments.first.localizedLabel), findsOneWidget);
    expect(find.text(s.clearAilment), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('несколько состояний', () {
    Future<void> open(WidgetTester tester, Widget w, {Size size = const Size(360, 760)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(w);
      await tester.pump();
    }

    FilledButton done(WidgetTester tester) =>
        tester.widget<FilledButton>(find.byKey(const Key('ailment-done')));

    Future<void> chip(WidgetTester tester, String id) async {
      final f = find.byKey(Key('ailment-chip-$id'));
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('касание отмечает, лист не закрывается, «Готово» уносит весь набор', (tester) async {
      List<Ailment>? saved;
      await open(tester, _sheet(ailmentTab: false, onAilment: true,
          onSave: (list) async => saved = list));

      // Набор не менялся — сохранять нечего.
      expect(done(tester).onPressed, isNull);

      await chip(tester, 'fatigue');
      await chip(tester, 'fever');
      expect(find.byKey(const Key('ailment-check-fatigue')), findsOneWidget);
      expect(find.byKey(const Key('ailment-check-fever')), findsOneWidget);
      expect(find.text('${trKey('ail.done')} · 3'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ailment-done')));
      await tester.pump();
      // Сперва тяжёлое (температура), потом средняя простуда, потом усталость.
      expect(saved?.map((a) => a.id), ['fever', 'cold', 'fatigue']);
    });

    testWidgets('снятые все отметки и «Готово» снимают самочувствие', (tester) async {
      var cleared = false;
      List<Ailment>? saved;
      await open(tester, _sheet(ailmentTab: false, onAilment: true,
          onSave: (list) async => saved = list, onClear: () async => cleared = true));

      await chip(tester, 'cold');
      await tester.tap(find.byKey(const Key('ailment-done')));
      await tester.pump();
      expect(cleared, isTrue);
      expect(saved, isNull);
    });

    testWidgets('320 точек и шрифт 1,3: ряды и кнопки без переполнения', (tester) async {
      await open(
        tester,
        _sheet(ailmentTab: false, onAilment: true, textScale: 1.3, size: const Size(320, 760),
            current: const ['fever', 'cold', 'cough', 'throat', 'headache']),
        size: const Size(320, 760),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
