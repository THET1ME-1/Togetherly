import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/memory.dart';
import 'package:love_app/screens/home/widgets/live_map_card.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Карточка «Совместная карта» на главной, когда партнёр не делится местом
/// (макет, артборд Home): полшара с местами, «12 · Наши места на карте»,
/// «Наши места» и «Поделиться своим» поровну.
void main() {
  Memory m(String id, double lat, double lng) => Memory(
        id: id,
        groupId: 'g',
        authorUid: 'a',
        authorName: 'А',
        type: MemoryType.photo,
        createdAt: DateTime(2025, 5, 1),
        latitude: lat,
        longitude: lng,
      );

  final memories = [
    for (var i = 0; i < 9; i++) m('home$i', 47.01 + i * .002, 28.86 + i * .002),
    m('paris', 48.8566, 2.3522),
    m('crete', 35.24, 24.81),
    m('luxor', 25.69, 32.64),
  ];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocaleService.instance.setLanguage(AppLanguage.ru);
    LiveMapCard.debugMemories = (_) => Stream.value(memories);
  });
  tearDown(() => LiveMapCard.debugMemories = null);

  Future<void> pump(WidgetTester t, {double width = 390, double scale = 1}) async {
    t.view.physicalSize = Size(width * 3, 900 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 900), textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: LiveMapCard(
              pairId: 'g',
              partnerUid: '',
              partnerName: 'Аня',
              partnerAvatarUrl: '',
              theme: AppThemes.newYear,
            ),
          ),
        ),
      ),
    ));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('без партнёра — места: число, подпись, две кнопки', (t) async {
    await pump(t);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('Наши места на карте'), findsOneWidget);
    expect(find.textContaining('12 мест'), findsOneWidget);
    final places = t.getRect(find.byKey(const ValueKey('map-card-places')));
    final share = t.getRect(find.byKey(const ValueKey('map-card-share')));
    expect(places.width, closeTo(share.width, .5));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('320 точек, шрифт 1,3 — без переполнений', (t) async {
    await pump(t, width: 320, scale: 1.3);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
