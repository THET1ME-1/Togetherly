import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/screens/chat/attach_preview_screen.dart';
import 'package:love_app/services/chat/media_prep.dart';
import 'package:love_app/services/chat/picked_media.dart';
import 'package:love_app/services/locale_service.dart';

/// Окно перед отправкой (экран 2 макета, 12.12.2026).
void main() {
  late Directory tmp;
  final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

  setUp(() async {
    LocaleService.instance.setLanguage(AppLanguage.ru);
    tmp = await Directory.systemTemp.createTemp('prev');
  });
  tearDown(() => tmp.delete(recursive: true));

  Future<List<PickedMedia>> items(int n) async => [
        for (var i = 0; i < n; i++)
          await () async {
            final f = File('${tmp.path}/p$i.png')..writeAsBytesSync(png);
            return i == 1
                ? PickedMedia(path: f.path, kind: ChatPickedKind.video, w: 1080, h: 1920, ms: 24000, bytes: 9000000, thumb: f.path)
                : PickedMedia(path: f.path, kind: ChatPickedKind.photo, w: 4032, h: 3024, bytes: 3000000);
          }(),
      ];

  Future<AttachPreviewResult?> pump(WidgetTester tester, List<PickedMedia> list,
      {Size size = const Size(390, 844), double scale = 1, Future<void> Function(WidgetTester)? act}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = size * 3;
    addTearDown(tester.view.reset);
    AttachPreviewResult? result;
    var closed = false;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await openAttachPreview(ctx,
                    items: list,
                    quality: ChatQuality.sharp,
                    pickMore: (_) async => [],
                    pickLater: () async => 1797100000000);
                closed = true;
              },
              child: const Text('открыть'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    if (act != null) await act(tester);
    await tester.pumpAndSettle();
    return closed ? result : null;
  }

  testWidgets('долгое нажатие «отправить» — «к утру», как у текста', (tester) async {
    final list = await items(2);
    final r = await pump(tester, list, act: (t) async {
      await t.longPress(find.byKey(const ValueKey('attach-send')));
    });
    expect(r?.deliverAt, 1797100000000);
    expect(r?.items.length, 2);
  });

  testWidgets('счёт «1 из 3», листание меняет его', (tester) async {
    final list = await items(3);
    await pump(tester, list, act: (t) async {
      expect(find.text('1 из 3'), findsOneWidget);
      await t.drag(find.byKey(const ValueKey('attach-pager')), const Offset(-250, 0));
      await t.pumpAndSettle();
      expect(find.text('2 из 3'), findsOneWidget);
    });
  });

  testWidgets('отправка отдаёт порядок, подпись и переключатели', (tester) async {
    final list = await items(3);
    final r = await pump(tester, list, act: (t) async {
      await t.tap(find.text('Чётко'));
      await t.pump();
      expect(find.text('Экономно'), findsOneWidget);
      await t.tap(find.text('Спрятать'));
      await t.tap(find.text('Альбомом'));
      await t.enterText(find.byType(TextField), 'Покупки');
      await t.tap(find.byKey(const ValueKey('attach-send')));
    });
    expect(r, isNotNull);
    expect(r!.items.map((m) => m.path), list.map((m) => m.path));
    expect(r.caption, 'Покупки');
    expect(r.quality, ChatQuality.economy);
    expect(r.spoiler, isTrue);
    expect(r.album, isFalse);
  });

  testWidgets('удалить текущее; удалили последнее — окно закрылось', (tester) async {
    final list = await items(2);
    final r = await pump(tester, list, act: (t) async {
      await t.tap(find.byKey(const ValueKey('attach-delete')));
      await t.pumpAndSettle();
      expect(find.text('1 из 1'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('attach-delete')));
    });
    expect(r, isNull);
  });

  testWidgets('с одним снимком «Альбомом» не показывается', (tester) async {
    await pump(tester, await items(1), act: (t) async {
      expect(find.text('Альбомом'), findsNothing);
    });
  });

  testWidgets('оценка объёма меняется с качеством', (tester) async {
    await pump(tester, await items(3), act: (t) async {
      final before = t.widget<Text>(find.byKey(const ValueKey('attach-estimate'))).data;
      await t.tap(find.text('Чётко'));
      await t.pump();
      final after = t.widget<Text>(find.byKey(const ValueKey('attach-estimate'))).data;
      expect(after, isNot(before));
    });
  });

  testWidgets('320 точек и шрифт 1,3: без переполнений', (tester) async {
    await pump(tester, await items(6), size: const Size(320, 640), scale: 1.3, act: (t) async {
      expect(t.takeException(), isNull);
    });
  });
}
