import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' show MapCamera;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:love_app/models/pair_places.dart' show mapMetersPerPx;
import 'package:love_app/models/pair_point.dart';
import 'package:love_app/screens/point_form_screen.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/widgets/map/point_pin.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Новая точка (TOG-7, макет «Наши точки»): всё выбирает человек — название,
/// зону, чей приход, сообщать ли о приходе и уходе.
void main() {
  final saved = <PairPoint>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocaleService.instance.setLanguage(AppLanguage.ru);
    PointFormScreen.debugNoTiles = true;
    PointFormScreen.debugSave = (p) async => saved.add(p);
    saved.clear();
  });
  tearDown(() {
    PointFormScreen.debugNoTiles = false;
    PointFormScreen.debugSave = null;
  });

  Future<void> pump(WidgetTester t, {PairPoint? edit, double width = 390, double scale = 1}) async {
    t.view.physicalSize = Size(width * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
        child: PointFormScreen(
          groupId: 'g',
          partnerUid: 'p1',
          partnerName: 'Аня',
          theme: AppThemes.newYear,
          edit: edit,
          start: const LatLng(47.0105, 28.8638),
        ),
      ),
    ));
    // Высоты панели и кнопки меряются после раскладки — пара кадров.
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Панель открывается свёрнутой: настройки — после касания ручки.
  Future<void> expand(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('point-panel-handle')));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> tap(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await t.pump(const Duration(milliseconds: 300));
  }

  /// Провести ползунок пальцем до доли [to] его ширины.
  Future<void> slide(WidgetTester t, String key, double to) async {
    final f = find.byKey(ValueKey(key));
    await t.ensureVisible(f);
    await t.pump();
    final r = t.getRect(f);
    final s = t.widget<Slider>(f);
    final from = (s.value - s.min) / (s.max - s.min);
    final g = await t.startGesture(Offset(r.left + r.width * from, r.center.dy));
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset(r.left + r.width * (from + (to - from) * i / 10), r.center.dy));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pump(const Duration(milliseconds: 300));
  }

  final grip = find.byKey(const ValueKey('point-zone-grip'));

  /// Потянуть ручку круга вправо (влево — минус) и дождаться карты.
  Future<void> pull(WidgetTester t, double dx) async {
    await t.timedDrag(grip, Offset(dx, 0), const Duration(milliseconds: 300));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('ручка: тянешь край круга — зона растёт и сжимается', (t) async {
    await pump(t);
    final at = t.getCenter(grip).dx;
    // Ручка на краю круга: он же нарисован на карте.
    final camera = MapCamera.of(t.element(find.byType(PointZoneLayer)));
    expect(at - 195, closeTo(200 / mapMetersPerPx(camera.zoom, 47.0105), 1));
    final g = await t.startGesture(t.getCenter(grip));
    await g.moveBy(const Offset(-20, 0));
    await g.moveBy(const Offset(-30, 0));
    await t.pump();
    expect(t.getCenter(grip).dx, closeTo(at - 50, 1), reason: 'ручка под пальцем');
    await g.up();
    await t.pump(const Duration(milliseconds: 600));
    await tap(t, 'point-save');
    expect(saved.single.radius, 120);
  });

  testWidgets('ручка: у края экрана карта отъезжает, и так до километра', (t) async {
    await pump(t);
    for (var i = 0; i < 8; i++) {
      await pull(t, 120);
      expect(t.getCenter(grip).dx, inInclusiveRange(195, 390 - 20));
    }
    await tap(t, 'point-save');
    expect(saved.single.radius, 1000);
  });

  testWidgets('ручка: меньше 50 м зона не становится', (t) async {
    await pump(t);
    for (var i = 0; i < 4; i++) {
      await pull(t, -120);
      expect(t.getCenter(grip).dx - 195, greaterThan(20));
    }
    await tap(t, 'point-save');
    expect(saved.single.radius, 50);
  });

  testWidgets('ползунок зоны: круг остаётся на видимой карте', (t) async {
    await pump(t);
    await expand(t);
    await slide(t, 'point-radius', 1);
    expect(t.getCenter(grip).dx, inInclusiveRange(195, 390 - 20));
    await tap(t, 'point-save');
    expect(saved.single.radius, 1000);
  });

  testWidgets('размер значка: капля растёт сразу и уходит в точку', (t) async {
    await pump(t);
    await expand(t);
    final pin = find.byType(PointPin);
    expect(t.getSize(pin).width, 44);
    final tip = t.getBottomLeft(pin).dy;
    await slide(t, 'point-pin-size', 1);
    expect(t.getSize(pin).width, closeTo(44 * 1.8, .01));
    expect(t.getBottomLeft(pin).dy, closeTo(tip, .5), reason: 'остриё на месте');
    await tap(t, 'point-save');
    expect(saved.single.pinScale, 1.8);
    expect(saved.single.radius, 200);
  });

  testWidgets('правка: размер значка и большая зона открываются как были', (t) async {
    await pump(t, edit: const PairPoint(
      id: 'x', groupId: 'g', authorUid: 'a', name: 'Кампус', icon: 'school',
      lat: 47.02, lng: 28.85, radius: 750, pinScale: .7,
    ));
    expect(t.getSize(find.byType(PointPin)).width, closeTo(44 * .7, .01));
    expect(t.getCenter(grip).dx, inInclusiveRange(195, 390 - 20));
    await tap(t, 'point-save');
    expect(saved.single.radius, 750);
    expect(saved.single.pinScale, .7);
  });

  testWidgets('по умолчанию: «Дом», зона 200, оба, приход вкл., уход выкл.', (t) async {
    await pump(t);
    await tap(t, 'point-save');
    expect(saved, hasLength(1));
    final p = saved.single;
    expect(p.name, 'Дом');
    expect(p.icon, 'home');
    expect(p.radius, 200);
    expect(p.who, 'both');
    expect(p.arrive, isTrue);
    expect(p.leave, isFalse);
    expect(p.lat, closeTo(47.0105, 1e-6));
  });

  testWidgets('выбор человека уходит в точку: работа, 100 м, только Аня, и уход', (t) async {
    await pump(t);
    await expand(t);
    await tap(t, 'point-preset-work');
    await slide(t, 'point-radius', pointRadiusToSlider(100));
    await tap(t, 'point-who-p1');
    await tap(t, 'point-leave');
    await tap(t, 'point-save');
    final p = saved.single;
    expect(p.name, 'Работа');
    expect(p.icon, 'work');
    expect(p.radius, 100);
    expect(p.who, 'p1');
    expect(p.leave, isTrue);
  });

  testWidgets('своё название: пустое не сохранить, вписанное — сохраняется', (t) async {
    await pump(t);
    await tap(t, 'point-custom');
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    final save = t.widget<FilledButton>(find.byKey(const ValueKey('point-save')));
    expect(save.onPressed, isNull);
    await t.enterText(find.byKey(const ValueKey('point-name')), 'Бабушка');
    await t.pump();
    await tap(t, 'point-save');
    expect(saved.single.name, 'Бабушка');
    expect(saved.single.icon, 'location_on');
  });

  testWidgets('правка: значения точки на месте, есть «Удалить точку»', (t) async {
    const edit = PairPoint(
      id: 'x', groupId: 'g', authorUid: 'a', name: 'Зал', icon: 'location_on',
      lat: 47.02, lng: 28.85, radius: 400, who: 'p1', arrive: false, leave: true,
    );
    await pump(t, edit: edit);
    expect(find.byKey(const ValueKey('point-delete')), findsOneWidget);
    expect(find.byKey(const ValueKey('point-custom')), findsOneWidget);
    await tap(t, 'point-save');
    final p = saved.single;
    expect(p.id, 'x');
    expect(p.name, 'Зал');
    expect(p.radius, 400);
    expect(p.who, 'p1');
    expect(p.arrive, isFalse);
    expect(p.leave, isTrue);
  });

  testWidgets('320 точек, шрифт 1,3 — без переполнений', (t) async {
    await pump(t, width: 320, scale: 1.3);
    await expand(t);
    expect(t.takeException(), isNull);
  });

  testWidgets('готовое название можно переименовать — значок остаётся', (t) async {
    await pump(t);
    await expand(t);
    await t.enterText(find.byKey(const ValueKey('point-name')), 'Дом мамы');
    await t.pump();
    await tap(t, 'point-save');
    expect(saved.single.name, 'Дом мамы');
    expect(saved.single.icon, 'home');
  });

  testWidgets('панель тянется: ручка разворачивает и сворачивает', (t) async {
    await pump(t);
    double top() => t.getTopLeft(find.byKey(const ValueKey('point-name'))).dy;
    final folded = top();
    await expand(t);
    expect(top(), lessThan(folded - 100));
    await expand(t);
    expect(top(), closeTo(folded, 1));
  });
}
