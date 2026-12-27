import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/memory.dart';
import 'package:love_app/models/pair_point.dart';
import 'package:love_app/screens/live_map_screen.dart';
import 'package:love_app/services/live_ask_service.dart';
import 'package:love_app/services/live_location_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «Где мы» с местами воспоминаний (макет «Б. Всё на одной карте»): экран
/// работает без точки партнёра — глобус с метками, строка «не делится
/// местом» с «Попросить», лента мест; касание места — его карточка.
List<PairPoint> points = const [];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocaleService.instance.setLanguage(AppLanguage.ru);
    // Партнёр есть, но место не показывает.
    LiveMapScreen.debugPartner = (_, _) => Stream.value(null);
    LiveMapScreen.debugNoTiles = true;
    LiveMapScreen.debugPoints = (_) => Stream.value(points);
  });
  tearDown(() {
    LiveMapScreen.debugPartner = null;
    LiveMapScreen.debugNoTiles = false;
    LiveMapScreen.debugPoints = null;
    points = const [];
  });

  Memory m(String id, double lat, double lng, {String? place, DateTime? at, String? title}) => Memory(
        id: id,
        groupId: 'g',
        authorUid: 'a',
        authorName: 'А',
        type: MemoryType.photo,
        createdAt: at ?? DateTime(2025, 5, 1),
        latitude: lat,
        longitude: lng,
        locationName: place,
        title: title,
      );

  // Как на скриншоте владельца: девять у дома, Париж, Крит, Луксор.
  final memories = [
    for (var i = 0; i < 9; i++) m('home$i', 47.01 + i * .002, 28.86 + i * .002, place: 'Кишинёв'),
    m('paris', 48.8566, 2.3522, place: 'Париж', title: 'Ужин у Сены'),
    m('crete', 35.24, 24.81, place: 'Крит'),
    m('luxor', 25.69, 32.64, place: 'Луксор'),
  ];

  Future<void> pump(WidgetTester t,
      {double width = 390, double scale = 1, ValueChanged<Memory>? onOpen, String partnerUid = 'p1'}) async {
    t.view.physicalSize = Size(width * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
        child: LiveMapScreen(
          pairId: 'g',
          partnerUid: partnerUid,
          partnerName: 'Аня',
          partnerAvatarUrl: '',
          myAvatarUrl: '',
          theme: AppThemes.newYear,
          memories: memories,
          onOpenMemory: onOpen,
        ),
      ),
    ));
    // Ожидание второй точки — 4 с, потом экран открывается тем, что есть.
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(seconds: 2));
    // Панель доезжает пружиной: кадр старта и кадр хода.
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
  }

  // Экран снят, его таймеры (ожидание своей точки 15 с) догорают.
  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  testWidgets('партнёр не делится: «не делится местом», «Попросить», 12 мест и 4 страны', (t) async {
    await pump(t);
    expect(find.text('Аня пока не делится местом'), findsOneWidget);
    expect(find.byKey(const ValueKey('live-ask')), findsOneWidget);
    // Я тоже не делюсь — строка с «Поделиться», «Ты на карте» нет.
    expect(find.byKey(const ValueKey('live-share-mine')), findsOneWidget);
    expect(find.text('Ты на карте · сейчас'), findsNothing);
    // Верх по макету: «Совместная карта · 12 мест».
    expect(find.descendant(of: find.byKey(const ValueKey('live-title')), matching: find.text('Совместная карта')),
        findsOneWidget);
    expect(find.text('Наши места'), findsOneWidget);
    // «12 мест» — в плашке сверху и в итоге панели «12 мест · 4 страны».
    expect(find.textContaining('12 мест'), findsNWidgets(2));
    expect(find.text('12 мест · 4 страны'), findsOneWidget);
    // Итог прижат к правому краю панели, как в макете: по линии строки
    // партнёра над ним.
    final rowRight = t.getRect(find.byKey(const ValueKey('live-not-sharing'))).right;
    expect(t.getRect(find.text('12 мест · 4 страны')).right, closeTo(rowRight, 1));
    expect(t.takeException(), isNull);
    await finish(t);
  });

  testWidgets('«Попросить» — просьба уходит, кнопка гаснет', (t) async {
    final sent = <String>[];
    LiveAskService.instance.debugSend = (g) async => sent.add(g);
    addTearDown(() => LiveAskService.instance.debugSend = null);
    await pump(t);
    await t.tap(find.byKey(const ValueKey('live-ask')));
    await t.pump(const Duration(milliseconds: 300));
    expect(sent, ['g']);
    expect(find.textContaining('Аня получит уведомление'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    await finish(t);
  });

  testWidgets('касание места в ленте — карточка, «Открыть воспоминание» открывает', (t) async {
    final opened = <String>[];
    await pump(t, onOpen: (mem) => opened.add(mem.id));
    await t.tap(find.text('Париж'));
    await t.pump(const Duration(seconds: 2));
    expect(find.byKey(const ValueKey('place-card-open')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('place-card-open')));
    expect(opened, ['paris']);
    await t.tap(find.byKey(const ValueKey('place-card-close')));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Наши места'), findsOneWidget);
    await finish(t);
  });

  testWidgets('панель тянется: вниз — остаётся верхняя строка, вверх — снова целиком', (t) async {
    await pump(t);
    final handle = find.byKey(const ValueKey('live-panel-handle'));
    expect(handle, findsOneWidget);
    double placesTop() => t.getRect(find.text('Наши места')).top;
    final open = placesTop();
    // Вниз: лента мест уходит за край, строка партнёра видна.
    await t.drag(handle, const Offset(0, 400));
    await t.pump(const Duration(seconds: 1));
    expect(placesTop(), greaterThan(844));
    expect(t.getRect(find.byKey(const ValueKey('live-not-sharing'))).top, lessThan(844 - 40));
    // Вверх — как было.
    await t.drag(handle, const Offset(0, -400));
    await t.pump(const Duration(seconds: 1));
    expect(placesTop(), closeTo(open, 1));
    // Касание ручки тоже сворачивает (пружине нужен кадр старта и кадр хода).
    await t.tap(handle);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(placesTop(), greaterThan(844));
    await finish(t);
  });

  testWidgets('без пары (solo): только места, ни строки партнёра, ни «Попросить»', (t) async {
    await pump(t, partnerUid: '');
    expect(find.textContaining('не делится'), findsNothing);
    expect(find.byKey(const ValueKey('live-ask')), findsNothing);
    expect(find.byKey(const ValueKey('live-share-mine')), findsNothing);
    expect(find.text('Наши места'), findsOneWidget);
    expect(t.takeException(), isNull);
    await finish(t);
  });

  testWidgets('320 точек, шрифт 1,3 — без переполнений', (t) async {
    points = const [
      PairPoint(id: 'p1', groupId: 'g', authorUid: 'a', name: 'Дом', icon: 'home', lat: 47.0105, lng: 28.8638),
      PairPoint(id: 'p2', groupId: 'g', authorUid: 'a', name: 'Очень длинное название работы', icon: 'work',
          lat: 47.03, lng: 28.83),
    ];
    await pump(t, width: 320, scale: 1.3);
    expect(t.takeException(), isNull);
    await finish(t);
  });

  group('наши точки', () {
    testWidgets('у пары — раздел с точками и «Отметить точку»', (t) async {
      points = const [
        PairPoint(id: 'p1', groupId: 'g', authorUid: 'a', name: 'Дом', icon: 'home', lat: 47.0105, lng: 28.8638),
      ];
      await pump(t);
      expect(find.text('Наши точки'), findsOneWidget);
      expect(find.byKey(const ValueKey('point-chip-p1')), findsOneWidget);
      expect(find.byKey(const ValueKey('point-add')), findsOneWidget);
      await finish(t);
    });

    testWidgets('партнёр в зоне точки — «Дом · Аня здесь»', (t) async {
      points = const [
        PairPoint(id: 'p1', groupId: 'g', authorUid: 'a', name: 'Дом', icon: 'home', lat: 47.0105, lng: 28.8638),
      ];
      LiveMapScreen.debugPartner = (_, _) => Stream.value(LivePoint(
          lat: 47.0106, lng: 28.8639, accuracy: 10, updatedAt: DateTime.now().millisecondsSinceEpoch));
      await pump(t);
      expect(find.textContaining('Аня здесь', findRichText: true), findsOneWidget);
      await finish(t);
    });

    testWidgets('без пары раздела нет: сообщать некому', (t) async {
      await pump(t, partnerUid: '');
      expect(find.byKey(const ValueKey('live-points')), findsNothing);
      await finish(t);
    });
  });
}
