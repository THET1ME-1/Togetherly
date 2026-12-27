import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:love_app/models/memory.dart';
import 'package:love_app/models/pair_data.dart';
import 'package:love_app/screens/memory_lane_screen.dart';
import 'package:love_app/services/countries_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/map/country_names.dart';
import 'package:love_app/services/map/country_shapes.dart';
import 'package:love_app/services/memory_repository.dart';
import 'package:love_app/services/pocketbase_service.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Журнал поездок в ленте воспоминаний: марка над записями поездки, вкладка
/// «Поездки», выделил — «В поездку». `SHOT=1` кладёт кадры в build/countries/.
final _shotKey = GlobalKey();
final _shots = Platform.environment['SHOT'] == '1';

String _token(String uid) {
  final exp = DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch ~/ 1000;
  return 'header.${base64Url.encode(utf8.encode(jsonEncode({'id': uid, 'exp': exp})))}.signature';
}

void main() {
  final sent = <Map<String, dynamic>>[];
  final now = DateTime.now();

  setUpAll(() async {
    // Без настоящего шрифта подписи шире экрана, и шапка карточки вылезает.
    for (final family in ['Unbounded', 'Onest']) {
      final loader = FontLoader(family);
      for (final x in Directory('assets').listSync(recursive: true).whereType<File>()) {
        if (x.path.contains(family) && x.path.endsWith('.ttf')) loader.addFont(x.readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await loader.load();
    }
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(icons.readAsBytes().then((b) => ByteData.sublistView(b)))).load();
    }
  });

  Memory m(String id, DateTime at, double? lat, double? lng, String place, {String author = 'me', String? title}) => Memory(
        id: id,
        groupId: 'g1',
        authorUid: author,
        authorName: author == 'me' ? 'Саша' : 'Аня',
        type: MemoryType.text,
        createdAt: at,
        latitude: lat,
        longitude: lng,
        locationName: place,
        title: title ?? place,
        caption: 'Заметка из $place',
      );

  // Неделю назад — Клуж без поездки; прошлый май — Сибиу внутри поездки.
  final fresh = now.subtract(const Duration(days: 7));
  final all = [
    m('cluj1', fresh, 46.77, 23.6, 'Клуж', title: 'Каток'),
    m('cluj2', fresh.subtract(const Duration(days: 1)), 46.77, 23.6, 'Клуж', author: 'p1', title: 'Рынок'),
    m('noplace', DateTime(2025, 9, 5, 12), null, null, '', title: 'Просто мысль'),
    m('sibiu2', DateTime(2024, 5, 4, 18), 45.79, 24.15, 'Сибиу', author: 'p1', title: 'Мост'),
    m('sibiu1', DateTime(2024, 5, 3, 12), 45.79, 24.15, 'Сибиу', title: 'Приехали'),
  ];
  const trip = 'trip00000000002';

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'uid': 'me',
      'connections': jsonEncode([
        {'id': 'solo', 'isSolo': true},
        {
          'id': 'c1', 'isPaired': true, 'pairId': 'g1', 'inviteCode': 'AB12CD', 'partnerName': 'Аня', 'startDate': '2023-08-05T00:00:00.000',
          'members': [{'uid': 'me', 'name': 'Саша', 'avatar': ''}, {'uid': 'p1', 'name': 'Аня', 'avatar': ''}],
        },
      ]),
      'activeConnectionIndex': 1,
    });
    PocketBaseService().debugUse(PocketBase(
      'https://togetherly.day',
      authStore: AuthStore()..save(_token('me'), RecordModel({'id': 'me'})),
      httpClientFactory: () => MockClient((_) async => throw const SocketException('нет сети')),
    ));
    LocaleService.instance.setLanguage(AppLanguage.ru);
    sent.clear();
    MemoryRepository.debugWatch = (_) => Stream.value(all);
    CountriesService.instance.debugSend = (b) async {
      sent.add(b);
      return b['op'] == 'state'
          ? {
              'ok': true,
              'people': <String, dynamic>{},
              'together': {'ROU': {'year': 2024, 'by': 'me', 'dream': false, 'at': 1}},
              'trips': [
                {'id': trip, 'code': 'ROU', 'who': 'both', 'exact': 'day', 'start': '2024-05-03', 'end': '2024-05-09', 'title': 'На машине до Сибиу', 'at': 2},
              ],
              'put': <String, dynamic>{},
            }
          : {'ok': true};
    };
  });
  tearDown(() {
    MemoryRepository.debugWatch = null;
    CountriesService.instance.debugReset();
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
      await t.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (!_shots) return;
    await t.runAsync(() async {
      final b = _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final data = await (await b.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
      Directory('build/countries').createSync(recursive: true);
      File('build/countries/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  Future<void> pump(WidgetTester t, {double width = 390, double scale = 1}) async {
    t.view.physicalSize = Size(width * 2, 844 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final pair = PairData();
    await t.runAsync(() async {
      await CountryShapes.load();
      await CountryNames.load();
      unawaited(pair.init(myName: 'Саша').catchError((_) {}));
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    expect(pair.isPaired, isTrue);
    await t.pumpWidget(RepaintBoundary(
      key: _shotKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Onest'),
        home: MediaQuery(
          data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
          child: MemoryLaneScreen(pairData: pair, theme: AppThemes.newYear),
        ),
      ),
    ));
    await settle(t);
    await settle(t);
  }

  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  final scroll = find.byType(Scrollable).first;

  testWidgets('свежая подсказка сверху, марка над записями поездки', (t) async {
    await pump(t);
    expect(find.textContaining('Румыния,'), findsOneWidget);
    expect(find.textContaining('Кажется, вы снова здесь были'), findsOneWidget);
    await shot(t, '20-lane');
    await t.dragUntilVisible(key('lane-band-$trip'), scroll, const Offset(0, -250));
    await settle(t);
    expect(find.textContaining('7\u00A0дней, 2\u00A0воспоминания'), findsOneWidget);
    await shot(t, '21-lane-band');
    await t.tap(key('lane-band-$trip'));
    await settle(t);
    expect(key('trip-screen'), findsOneWidget);
    expect(t.takeException(), isNull);
    await finish(t);
  });

  testWidgets('«Поездки»: весь журнал и новая поездка', (t) async {
    await pump(t);
    await t.tap(key('lane-trips'));
    await settle(t);
    expect(key('trip-row-$trip'), findsOneWidget);
    expect(find.text('Просто мысль'), findsNothing);
    await shot(t, '22-lane-trips');
    await t.tap(key('lane-new-trip'));
    await settle(t);
    expect(find.text('Куда?'), findsOneWidget);
    await finish(t);
  });

  testWidgets('выделил записи — «В поездку» — новая с датами из записей', (t) async {
    await pump(t);
    await t.dragUntilVisible(find.text('Рынок'), scroll, const Offset(0, -150));
    await settle(t);
    await t.longPress(find.text('Рынок'));
    await settle(t);
    await t.tap(find.text('Выбрать несколько'));
    await settle(t);
    await shot(t, '23-lane-select');
    await t.tap(key('feed-select-trip'));
    await settle(t);
    // Поездка мая 2024 далеко по датам — первой стоит новая.
    expect(t.getTopLeft(key('trip-option-new')).dy, lessThan(t.getTopLeft(key('trip-option-$trip')).dy));
    await shot(t, '24-lane-pick');
    await t.tap(key('trip-option-$trip'));
    await settle(t);
    expect(sent.last, {'groupId': 'g1', 'op': 'trip_put', 'ids': ['cluj2'], 'trip': trip});
    expect(key('feed-select-trip'), findsNothing);
    expect(t.takeException(), isNull);
    await finish(t);
  });

  testWidgets('узкий экран 320 и шрифт 1,3', (t) async {
    await pump(t, width: 320, scale: 1.3);
    await shot(t, '25-lane-320');
    await t.tap(key('lane-trips'));
    await settle(t);
    await shot(t, '26-trips-320');
    expect(t.takeException(), isNull);
    await finish(t);
  });
}
