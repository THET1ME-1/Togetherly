import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:love_app/screens/chat/chat_place_screen.dart';
import 'package:love_app/services/chat/nearby_places.dart';
import 'package:love_app/services/locale_service.dart';

/// Экран места из скрепки — экран 7 макета.
void main() {
  setUp(() {
    LocaleService.instance.setLanguage(AppLanguage.ru);
    ChatPlaceScreen.debugNoMap = true;
  });
  tearDown(() => ChatPlaceScreen.debugNoMap = false);

  const start = LatLng(47.0245, 28.8323);
  final nearby = [
    const NearbyPlace(name: 'Наше место', kind: NearbyKind.ours, point: LatLng(47.03, 28.84), meters: 2100),
    const NearbyPlace(name: 'Кофейня у парка', kind: NearbyKind.cafe, point: LatLng(47.025, 28.833), meters: 120),
  ];

  Future<Future<PlacePick?> Function()> open(WidgetTester t, {double width = 390, double scale = 1}) async {
    PlacePick? picked;
    var done = false;
    t.view.physicalSize = Size(width * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 844), textScaler: TextScaler.linear(scale)),
        child: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                picked = await openChatPlace(ctx,
                    start: start, nearby: (_) async => nearby, address: (_) async => 'ул. Пушкина, 12');
                done = true;
              },
              child: const Text('открыть'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('открыть'));
    await t.pumpAndSettle();
    return () async => done ? picked : null;
  }

  testWidgets('адрес под кнопкой и отправка точки', (t) async {
    final r = await open(t);
    expect(find.textContaining('ул. Пушкина, 12'), findsOneWidget);
    await t.tap(find.text('Отправить точку на карте'));
    await t.pumpAndSettle();
    final p = await r() as PlacePoint;
    expect((p.lat, p.lng, p.addr), (47.0245, 28.8323, 'ул. Пушкина, 12'));
  });

  testWidgets('«Делиться, где я» — на выбранный срок, по умолчанию час', (t) async {
    final r = await open(t);
    await t.tap(find.text('8 часов'));
    await t.pump();
    await t.tap(find.text('Делиться, где я'));
    await t.pumpAndSettle();
    expect((await r() as PlaceLive).duration, const Duration(hours: 8));
  });

  testWidgets('«Рядом»: наше место и заведение, касание отправляет его', (t) async {
    final r = await open(t);
    expect(find.text('Наше место'), findsOneWidget);
    expect(find.text('2,1 км'), findsOneWidget);
    await t.tap(find.text('Кофейня у парка'));
    await t.pumpAndSettle();
    final p = await r() as PlacePoint;
    expect((p.title, p.lat), ('Кофейня у парка', 47.025));
  });

  testWidgets('320 точек, шрифт 1,3', (t) async {
    await open(t, width: 320, scale: 1.3);
    expect(t.takeException(), isNull);
  });
}
