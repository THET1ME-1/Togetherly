import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/chat/attach/attach_sheet.dart';

/// Лист скрепки (экран 1 макета, 12.12.2026): «Фото и видео», «Камера»,
/// «Файл», «Место», «Песня», «Воспоминание».
void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  Future<AttachChoice?> openAndTap(WidgetTester tester, String label,
      {Size size = const Size(390, 844), double scale = 1}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = size * 3;
    addTearDown(tester.view.reset);
    AttachChoice? got;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: TextButton(
                onPressed: () async => got = await showAttachSheet(ctx, partnerName: 'Аня'),
                child: const Text('открыть'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    return got;
  }

  testWidgets('шесть пунктов, каждый возвращает свой выбор', (tester) async {
    final cases = {
      'Фото и видео': AttachChoice.photos,
      'Камера': AttachChoice.camera,
      'Файл': AttachChoice.file,
      'Место': AttachChoice.place,
      'Песня': AttachChoice.song,
      'Воспоминание': AttachChoice.memory,
    };
    for (final e in cases.entries) {
      expect(await openAndTap(tester, e.key), e.value, reason: e.key);
    }
  });

  testWidgets('заголовок говорит, кто увидит', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: TextButton(
              onPressed: () => showAttachSheet(ctx, partnerName: 'Аня'), child: const Text('о')),
        ),
      ),
    ));
    await tester.tap(find.text('о'));
    await tester.pumpAndSettle();
    expect(find.text('Прикрепить'), findsOneWidget);
    expect(find.text('Аня увидит сразу'), findsOneWidget);
  });

  testWidgets('320 точек и шрифт 1,3: без переполнений', (tester) async {
    expect(await openAndTap(tester, 'Песня', size: const Size(320, 640), scale: 1.3),
        AttachChoice.song);
  });
}
