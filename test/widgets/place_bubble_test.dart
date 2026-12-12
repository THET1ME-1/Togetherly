import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/chat/attach/place_bubble.dart';

/// Место и живое место в ленте (экран 7 макета).
void main() {
  setUp(() {
    LocaleService.instance.setLanguage(AppLanguage.ru);
    PlaceMap.debugNoMap = true;
  });
  tearDown(() => PlaceMap.debugNoMap = false);

  Future<void> pump(WidgetTester t, Widget child, {double width = 360, double scale = 1}) async {
    t.view.physicalSize = Size(width * 3, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: Center(child: SizedBox(width: width * 0.72 - 8, child: child))),
      ),
    ));
    await t.pump();
  }

  test('снимок карты: имя по точке, палитре, размеру; пустой кадр не берётся', () {
    expect(placeSnapKey(const LatLng(47.024512, 28.832311), 'pink', 600, 450), '47.02451_28.83231_pink_600x450');
    const land = Color(0xFFC8C8C8);
    final flat = Uint8List(4 * 10000)..fillRange(0, 4 * 10000, 200);
    expect(snapLooksDrawn(flat, background: land), isFalse);
    // Однотонный парк — не цвет суши: снимок годится.
    final park = Uint8List(4 * 10000);
    for (var i = 0; i < park.length; i += 4) {
      park[i] = 120;
      park[i + 1] = 190;
      park[i + 2] = 120;
    }
    expect(snapLooksDrawn(park, background: land), isTrue);
  });

  test('ссылка в карты: точка и подпись', () {
    final u = mapsLinkFor(47.0245, 28.8323, 'Кофейня', ios: false);
    expect(u.toString(), startsWith('geo:47.0245,28.8323?q=47.0245,28.8323'));
    expect(u.toString(), contains(Uri.encodeComponent('Кофейня')));
    expect(mapsLinkFor(47.0245, 28.8323, '', ios: true).host, 'maps.apple.com');
  });

  testWidgets('место: название, «адрес · 1,4 км от тебя», касание открывает', (t) async {
    var opened = 0;
    await pump(t, PlaceBubble(
        att: const ChatAttachment(kind: ChatAttachKind.place, lat: 47.02, lng: 28.83, title: 'Кофейня', addr: 'ул. Пушкина, 12'),
        foreground: Colors.black,
        meters: 1400,
        onOpen: () => opened++));
    expect(find.text('Кофейня'), findsOneWidget);
    expect(find.text('ул. Пушкина, 12 · 1,4 км от тебя'), findsOneWidget);
    await t.tap(find.byType(PlaceBubble));
    expect(opened, 1);
  });

  testWidgets('живое: «ещё 60 мин», точка едет, по сроку — «больше не делится»', (t) async {
    final now = DateTime(2026, 12, 12, 13, 30);
    final until = DateTime(2026, 12, 12, 14, 30);
    final points = StreamController<LatLng?>();
    addTearDown(points.close);
    var stopped = 0;
    await pump(t, LiveBubble(
      att: ChatAttachment(kind: ChatAttachKind.live, lat: 47.02, lng: 28.83, until: until.millisecondsSinceEpoch),
      foreground: Colors.black,
      title: 'Аня делится, где она',
      points: points.stream,
      clock: () => now,
      onStop: () => stopped++,
      onOpen: (_) {},
    ));
    expect(find.text('Аня делится, где она'), findsOneWidget);
    expect(find.text('Ещё 1 ч · открыть на карте'), findsOneWidget);
    points.add(const LatLng(47.03, 28.84));
    // Событие потока доходит микрозадачей, кадр после неё — следующий.
    await t.pump();
    await t.pump();
    expect(find.byKey(const ValueKey('live-point-47.03,28.84')), findsOneWidget);
    await t.tap(find.text('Остановить'));
    expect(stopped, 1);

    await pump(t, LiveBubble(
      att: ChatAttachment(kind: ChatAttachKind.live, lat: 47.02, lng: 28.83, until: until.millisecondsSinceEpoch),
      foreground: Colors.black,
      title: 'Аня делится, где она',
      points: const Stream.empty(),
      clock: () => until.add(const Duration(minutes: 1)),
      onOpen: (_) {},
    ));
    expect(find.text('Больше не делится'), findsOneWidget);
    expect(find.text('Остановить'), findsNothing);
  });

  testWidgets('8 часов — «Ещё 8 ч», дальше часы и минуты', (t) async {
    final now = DateTime(2026, 12, 12, 10);
    Future<void> at(Duration left) => pump(t, LiveBubble(
          att: ChatAttachment(kind: ChatAttachKind.live, lat: 1, lng: 2, until: now.add(left).millisecondsSinceEpoch),
          foreground: Colors.black,
          title: 'Ты делишься, где ты',
          points: const Stream.empty(),
          clock: () => now,
          onOpen: (_) {},
        ));
    await at(const Duration(hours: 8));
    expect(find.text('Ещё 8 ч · открыть на карте'), findsOneWidget);
    await at(const Duration(hours: 7, minutes: 59));
    expect(find.text('Ещё 7 ч 59 мин · открыть на карте'), findsOneWidget);
  });

  testWidgets('320 точек, шрифт 1,3', (t) async {
    await pump(t, PlaceBubble(
        att: const ChatAttachment(kind: ChatAttachKind.place, lat: 47.02, lng: 28.83,
            title: 'Очень длинное название места у самой набережной', addr: 'Очень длинный адрес, дом 12, подъезд 3'),
        foreground: Colors.black, onOpen: () {}), width: 320, scale: 1.3);
    expect(t.takeException(), isNull);
  });
}
