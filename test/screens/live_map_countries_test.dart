import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/memory.dart';
import 'package:love_app/models/pair_point.dart';
import 'package:love_app/screens/countries/country_dream_screen.dart';
import 'package:love_app/screens/countries/country_share_screen.dart';
import 'package:love_app/screens/live_map_screen.dart';
import 'package:love_app/services/countries_service.dart';
import 'package:love_app/services/live_location_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/map/country_names.dart';
import 'package:love_app/services/map/country_shapes.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Страны на «Совместной карте» (макет 27.12.2026,
/// https://claude.ai/artifact/3bAuuB3V8XJbqpGUqoz5AP). С `SHOT=1` кладёт кадры
/// в build/countries/.
final _shotKey = GlobalKey();
final _shots = Platform.environment['SHOT'] == '1';

Map<String, dynamic> been(int y) => {'been': 1, 'year': y, 'want': false};
const want = {'been': 0, 'year': null, 'want': true};

final full = {
  'ok': true,
  'people': {
    'me': {'DEU': been(2023), 'AUT': been(2023), 'UKR': been(2019), 'HUN': been(2022), 'EGY': been(2017), 'ITA': want, 'ISL': want},
    'p1': {'UKR': been(2018), 'HUN': been(2020), 'POL': been(2022), 'CZE': been(2023), 'GRC': been(2019), 'ITA': want, 'JPN': want, 'ESP': want},
  },
  'together': {
    for (final e in {'MDA': 2021, 'ROU': 2024, 'BGR': 2025}.entries) e.key: {'year': e.value, 'by': 'me', 'dream': false, 'at': 1},
  },
};

void main() {
  final sent = <Map<String, dynamic>>[];
  Map<String, dynamic> state = full;

  setUpAll(() async {
    // Без настоящего шрифта подписи шире, и раскладка другая.
    for (final (family, file) in [
      ('Unbounded', 'Unbounded'),
      ('Onest', 'Onest'),
    ]) {
      final f = Directory('assets').listSync(recursive: true).whereType<File>().where(
          (x) => x.path.contains(file) && (x.path.endsWith('.ttf') || x.path.endsWith('.otf')));
      final loader = FontLoader(family);
      for (final x in f) {
        loader.addFont(x.readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await loader.load();
    }
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(icons.readAsBytes().then((b) => ByteData.sublistView(b)))).load();
    }
  });

  // Своя точка — Кишинёв.
  void mockMe({bool on = true}) {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final me = {
      'latitude': 47.01, 'longitude': 28.86, 'timestamp': DateTime.now().millisecondsSinceEpoch, 'accuracy': 10.0,
      'altitude': 0.0, 'altitude_accuracy': 0.0, 'heading': 0.0, 'heading_accuracy': 0.0, 'speed': 0.0, 'speed_accuracy': 0.0,
    };
    m.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'), (c) async => switch (c.method) {
          'checkPermission' || 'requestPermission' => on ? 2 : 0,
          'isLocationServiceEnabled' => true,
          'getLastKnownPosition' || 'getCurrentPosition' => on ? me : null,
          _ => null,
        });
    for (final name in ['geolocator_updates', 'geolocator_service_updates']) {
      m.setMockStreamHandler(
          EventChannel('flutter.baseflow.com/$name'),
          MockStreamHandler.inline(onListen: (_, sink) {
            if (on && name == 'geolocator_updates') sink.success(me);
          }));
    }
  }

  setUp(() {
    mockMe();
    SharedPreferences.setMockInitialValues({});
    LocaleService.instance.setLanguage(AppLanguage.ru);
    sent.clear();
    state = full;
    LiveMapScreen.debugMyUid = 'me';
    LiveMapScreen.debugNoTiles = true;
    LiveMapScreen.debugPoints = (_) => Stream.value(const <PairPoint>[]);
    LiveMapScreen.debugPartner = (_, _) =>
        Stream.value(LivePoint(lat: 52.52, lng: 13.4, accuracy: 20, updatedAt: DateTime.now().millisecondsSinceEpoch));
    CountriesService.instance.debugSend = (b) async {
      sent.add(b);
      return b['op'] == 'state' ? state : {'ok': true};
    };
  });
  tearDown(() {
    LiveMapScreen.debugMyUid = null;
    LiveMapScreen.debugNoTiles = false;
    LiveMapScreen.debugPoints = null;
    LiveMapScreen.debugPartner = null;
    CountriesService.instance.debugReset();
  });

  Memory m(String id, double lat, double lng, String place, String author, int year) => Memory(
        id: id,
        groupId: 'g',
        authorUid: author,
        authorName: 'А',
        type: MemoryType.photo,
        createdAt: DateTime(year, 5, 1),
        latitude: lat,
        longitude: lng,
        locationName: place,
      );

  final memories = [
    m('brasov', 45.65, 25.6, 'Брашов', 'me', 2024),
    m('varna', 43.2, 27.9, 'Варна', 'p1', 2025),
    m('istanbul', 41.0, 28.98, 'Стамбул', 'me', 2022),
  ];

  Future<void> pump(WidgetTester t,
      {double width = 390, double scale = 1, AppTheme theme = AppThemes.newYear, List<Memory>? places}) async {
    t.view.physicalSize = Size(width * 2, 844 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      await CountryShapes.load();
      await CountryNames.load();
    });
    await t.pumpWidget(RepaintBoundary(
      key: _shotKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: MediaQuery(
          data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
          child: LiveMapScreen(
            pairId: 'g',
            partnerUid: 'p1',
            partnerName: 'Аня',
            partnerGender: 'female',
            partnerAvatarUrl: '',
            myAvatarUrl: '',
            theme: theme,
            memories: places ?? memories,
          ),
        ),
      ),
    ));
    for (var i = 0; i < 12; i++) {
      // Названия и контуры дочитываются в настоящем времени.
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 600));
    }
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (!_shots) return;
    await t.runAsync(() async {
      final b = _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('build/countries').createSync(recursive: true);
      File('build/countries/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  /// Панель листается пальцем, пока нужное не окажется на экране.
  Future<void> reveal(WidgetTester t, Finder f) async {
    for (var i = 0; i < 8 && t.getCenter(f).dy > 780; i++) {
      await t.dragFrom(Offset(t.view.physicalSize.width / t.view.devicePixelRatio / 2, 600), const Offset(0, -160));
      await settle(t);
    }
    expect(t.getCenter(f).dy, lessThan(844));
  }

  String count(WidgetTester t, String k) =>
      (t.widgetList<Text>(find.descendant(of: key('country-count-$k'), matching: find.byType(Text))).first).data!;

  testWidgets('счёт виден сразу, фильтр включается и снимается', (t) async {
    await pump(t);
    // Стамбул — моё воспоминание: +1 мне.
    expect(count(t, 'together'), '3');
    expect(count(t, 'me'), '9');
    expect(count(t, 'partner'), '8');
    expect(t.getRect(key('country-count-me')).bottom, lessThan(844));
    // Остальное ждёт за краем: карту не закрывает.
    expect(t.getRect(key('country-strip')).top, greaterThan(844 - 40));
    await shot(t, '1-home');
    await t.tap(key('country-count-together'));
    await settle(t);
    await shot(t, '2-filter');
    await t.tap(key('country-count-together'));
    await settle(t);
    expect(t.takeException(), isNull);
    await finish(t);
  });

  testWidgets('подсказка: поездка из фото одним касанием, страна общая, её экран открыт', (t) async {
    await pump(t);
    await t.tap(key('live-panel-handle'));
    await settle(t);
    // Свежие первыми: Болгария, май 2025.
    expect(find.textContaining('Похоже, это была поездка'), findsOneWidget);
    await shot(t, '3-full');
    await t.tap(key('trip-later-BGR:varna'));
    await settle(t);
    await t.tap(key('trip-both-ROU:brasov'));
    await settle(t);
    final q = sent.lastWhere((b) => b['op'] == 'trip_set')['trip'] as Map;
    expect([q['code'], q['who'], q['exact'], q['start'], q['end']], ['ROU', 'both', 'day', '2024-05-01', '2024-05-01']);
    expect(key('trip-screen'), findsOneWidget);
    expect(find.text('1-я'), findsOneWidget);
    await shot(t, '3-trip-fresh');
    expect(t.takeException(), isNull);
    await finish(t);
  });

  testWidgets('дома поездку не предлагаем, спрашиваем одним вопросом', (t) async {
    final home = [for (var i = 1; i <= 6; i++) m('h$i', 47.0, 28.85, 'Кишинёв', i.isEven ? 'me' : 'p1', 2020 + i)];
    final year = [
      for (final (i, x) in home.indexed)
        Memory(id: x.id, groupId: 'g', authorUid: x.authorUid, authorName: 'А', type: MemoryType.photo,
            createdAt: DateTime(2026, i + 1, 3), latitude: 47.0, longitude: 28.85, locationName: 'Кишинёв'),
    ];
    state = {'ok': true, 'people': <String, dynamic>{}, 'together': <String, dynamic>{}};
    await pump(t, places: year);
    await t.tap(key('live-panel-handle'));
    await settle(t);
    expect(find.text('Молдова есть в ваших воспоминаниях'), findsOneWidget);
    await t.tap(key('country-ask-yes'));
    await settle(t);
    expect(sent.last, {'groupId': 'g', 'op': 'set', 'code': 'MDA', 'what': 'together', 'on': true, 'year': 2026});
    expect(key('country-ask'), findsNothing);
    await finish(t);
  });

  testWidgets('новая поездка: страна из списка, даты в календаре, марка на карточке', (t) async {
    await pump(t);
    await t.tap(key('live-panel-handle'));
    await settle(t);
    await t.tap(key('country-all'));
    await settle(t);
    await shot(t, '4-list');
    await t.enterText(key('country-search'), 'герм');
    await settle(t);
    await t.tap(key('country-row-DEU'));
    await settle(t);
    expect(find.text('Германия'), findsOneWidget);
    await shot(t, '5-card');
    await t.tap(key('country-trip'));
    await settle(t);
    // Год и месяц — через заголовок календаря.
    await t.tap(key('trip-cal-title'));
    await settle(t);
    await t.tap(key('trip-year-2023'));
    await settle(t);
    await t.tap(key('trip-month-6'));
    await settle(t);
    await t.tap(key('trip-day-9'));
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(key('trip-day-14'));
    await settle(t);
    expect(find.text('9–14 июн 2023'), findsOneWidget);
    await shot(t, '5-form');
    await t.tap(key('trip-save'));
    await settle(t);
    final q = sent.lastWhere((b) => b['op'] == 'trip_set')['trip'] as Map;
    expect([q['code'], q['start'], q['end']], ['DEU', '2023-06-09', '2023-06-14']);
    expect(find.text('9–14 июня 2023'), findsOneWidget);
    await t.tap(find.descendant(of: key('trip-screen'), matching: find.byIcon(Icons.arrow_back_rounded)));
    await settle(t);
    expect(find.text('1\u00A0поездка, 6\u00A0дней'), findsOneWidget);
    await shot(t, '5-card-trip');
    await t.tap(key('country-close'));
    await settle(t);
    expect(count(t, 'together'), '4');
    expect(t.takeException(), isNull);
    await finish(t);
  });

  testWidgets('журнал: посещения по порядку, правка, удаление', (t) async {
    state = {
      ...full,
      'trips': [
        {'id': 'trip00000000001', 'code': 'ROU', 'who': 'me', 'exact': 'year', 'start': '2019-01-01', 'end': '2019-12-31', 'title': 'С родителями', 'at': 1},
        {'id': 'trip00000000002', 'code': 'ROU', 'who': 'both', 'exact': 'day', 'start': '2024-04-29', 'end': '2024-05-04', 'title': 'На машине до Сибиу', 'note': 'Опоздали на последний автобус и шли пешком через весь город', 'at': 2},
      ],
      'put': <String, dynamic>{},
    };
    await pump(t);
    await t.tap(key('live-panel-handle'));
    await settle(t);
    await t.tap(key('country-all'));
    await settle(t);
    await t.tap(key('country-tile-ROU'));
    await settle(t);
    expect(find.text('2\u00A0поездки, 6\u00A0дней'), findsOneWidget);
    await shot(t, '15-card-stamps');
    await t.tap(key('country-journal'));
    await settle(t);
    expect(find.text('2-я поездка'), findsOneWidget);
    expect(find.text('1-я поездка'), findsOneWidget);
    await shot(t, '16-journal');
    await t.tap(key('trip-row-trip00000000002'));
    await settle(t);
    // Брашов 1 мая лёг внутрь сам.
    expect(key('trip-memory-brasov'), findsOneWidget);
    await shot(t, '17-trip');
    await t.tap(key('trip-edit'));
    await settle(t);
    await shot(t, '18-edit');
    await t.scrollUntilVisible(key('trip-delete'), 300, scrollable: find.descendant(of: key('trip-form'), matching: find.byType(Scrollable)).first);
    await t.tap(key('trip-delete'));
    await settle(t);
    await t.tap(find.widgetWithText(FilledButton, 'Удалить поездку').last);
    await settle(t);
    expect(sent.last['op'], 'trip_del');
    expect(key('country-journal'), findsOneWidget);
    expect(find.text('2-я поездка'), findsNothing);
    expect(t.takeException(), isNull);
    await finish(t);
  });

  testWidgets('нажатие на глобус открывает страну, море закрывает', (t) async {
    mockMe(on: false);
    await pump(t, places: const []);
    // Одна точка — экран открылся картой; шар рядом.
    await t.tap(key('live-to-globe'));
    await settle(t);
    // Середина шара без своей точки — Берлин.
    final h = t.getRect(key('live-panel-handle')).top;
    await t.tapAt(Offset(195, (60 + h) / 2));
    await settle(t);
    expect(find.text('Германия'), findsOneWidget);
    // Закрыли — шар вернулся к людям, панель снова со счётом.
    await t.tap(key('country-close'));
    await settle(t);
    expect(key('country-count-me'), findsOneWidget);
    expect(t.takeException(), isNull);
    await finish(t);
  });

  testWidgets('мечта обоих сбылась — свой экран', (t) async {
    await pump(t);
    await t.tap(key('live-panel-handle'));
    await settle(t);
    await reveal(t, key('country-want-ITA'));
    await t.tap(key('country-want-ITA'));
    await settle(t);
    expect(find.text('Хотите сюда оба'), findsOneWidget);
    await shot(t, '6-want');
    // Дат можно не помнить: хватает «Не помню» и «Сохранить».
    await t.tap(key('country-trip'));
    await settle(t);
    await t.tap(key('trip-seg-none'));
    await settle(t);
    await t.tap(key('trip-save'));
    await settle(t);
    await t.tap(find.descendant(of: key('trip-screen'), matching: find.byIcon(Icons.arrow_back_rounded)));
    await settle(t);
    expect(find.byType(CountryDreamScreen), findsOneWidget);
    expect(find.text('Мечта сбылась'), findsOneWidget);
    await shot(t, '7-dream');
    await t.tap(key('country-dream-next'));
    await settle(t);
    expect(find.byType(CountryDreamScreen), findsNothing);
    await finish(t);
  });

  testWidgets('картинка для друзей', (t) async {
    await pump(t);
    await t.tap(key('live-panel-handle'));
    await settle(t);
    await t.tap(key('country-share'));
    await settle(t);
    expect(find.byType(CountryPoster), findsOneWidget);
    await shot(t, '8-share');
    expect(t.takeException(), isNull);
    await finish(t);
  });

  testWidgets('место ведёт в страну', (t) async {
    await pump(t);
    await t.tap(key('live-panel-handle'));
    await settle(t);
    // Панель раскрыта до потолка: тот же жест листает её содержимое.
    final f = find.text('Брашов');
    final before = t.getCenter(f).dy;
    await t.dragFrom(const Offset(195, 600), const Offset(0, -200));
    await settle(t);
    expect(t.getCenter(f).dy, lessThan(before - 100));
    await reveal(t, f);
    await t.tap(f);
    await settle(t);
    await shot(t, '9-place');
    await t.tap(key('place-country'));
    await settle(t);
    expect(find.text('Румыния'), findsOneWidget);
    await shot(t, '10-card-photos');
    await finish(t);
  });

  testWidgets('новая пара: «Закрась первую страну»', (t) async {
    mockMe(on: false);
    state = {'ok': true, 'people': <String, dynamic>{}, 'together': <String, dynamic>{}};
    LiveMapScreen.debugPartner = (_, _) => Stream.value(null);
    await pump(t, places: const []);
    expect(find.text('Закрась первую страну'), findsOneWidget);
    await shot(t, '11-empty');
    await t.tap(key('country-first'));
    await settle(t);
    expect(key('country-search'), findsOneWidget);
    await finish(t);
  });

  for (final (name, theme) in [('dark', AppThemes.newYearDark), ('light', AppThemes.newYear)]) {
    testWidgets('узкий экран 320 и шрифт 1,3 — $name', (t) async {
      await pump(t, width: 320, scale: 1.3, theme: theme);
      await shot(t, '12-320-$name');
      await t.tap(key('live-panel-handle'));
      await settle(t);
      await shot(t, '13-320-full-$name');
      await reveal(t, key('country-want-ITA'));
      await t.tap(key('country-want-ITA'));
      await settle(t);
      expect(key('country-name'), findsOneWidget);
      await settle(t);
      await shot(t, '14-320-card-$name');
      expect(t.takeException(), isNull);
      await finish(t);
    });
  }
}
