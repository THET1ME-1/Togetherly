// Лист смены баннера: строка GIF — вещь Togetherly+. Без Плюса она с замком
// и подписью, с Плюсом без них, а там, где Плюса нет вовсе, её нет.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/user_data.dart';
import 'package:love_app/screens/profile/banner_source_sheet.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/plus_access.dart';

void main() {
  final cs = ColorScheme.fromSeed(seedColor: const Color(0xFFFF7E8B));

  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  Future<void> pumpSheet(
    WidgetTester tester,
    PlusGate gate, {
    double width = 393,
    double scale = 1,
    bool canRemove = false,
  }) async {
    tester.view.physicalSize = Size(width * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: BannerSourceSheet(cs: cs, gifGate: gate, canRemove: canRemove),
        ),
      ),
    ));
  }

  testWidgets('без Плюса GIF с замком и подписью Togetherly+', (tester) async {
    await pumpSheet(tester, PlusGate.locked);
    expect(find.text('Анимированный GIF'), findsOneWidget);
    expect(find.text('Togetherly+'), findsOneWidget);
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
  });

  testWidgets('с Плюсом GIF без замка', (tester) async {
    await pumpSheet(tester, PlusGate.open);
    expect(find.text('Анимированный GIF'), findsOneWidget);
    expect(find.text('Togetherly+'), findsNothing);
    expect(find.byIcon(Icons.lock_rounded), findsNothing);
  });

  testWidgets('где Плюса нет, строки GIF нет', (tester) async {
    await pumpSheet(tester, PlusGate.hidden);
    expect(find.text('Анимированный GIF'), findsNothing);
    expect(find.text(LocaleService.current.photoFromGallery), findsOneWidget);
  });

  testWidgets('нажатие на строку отдаёт выбор', (tester) async {
    BannerSource? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showBannerSourceSheet(
              context,
              cs: cs,
              gifGate: PlusGate.locked,
            ),
            child: const Text('баннер'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('баннер'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Анимированный GIF'));
    await tester.pumpAndSettle();
    expect(picked, BannerSource.gif);
  });

  // Письмо 26.12.2026: «не могу удалить обложку в профиле своего аккаунта».
  testWidgets('убрать обложку можно, только когда она стоит', (tester) async {
    await pumpSheet(tester, PlusGate.open);
    expect(find.text('Убрать обложку'), findsNothing);
    await pumpSheet(tester, PlusGate.open, canRemove: true);
    expect(find.text('Убрать обложку'), findsOneWidget);
  });

  test('обложка после ответа сервера', () {
    String after(String local, String seen, String? server) =>
        UserData.bannerAfterSync(local: local, seen: seen, server: server);
    expect(after('a', 'a', ''), '', reason: 'сняли с другого телефона');
    expect(after('b', 'a', ''), 'b', reason: 'новая ещё не дошла до сервера');
    expect(after('a', 'a', 'b'), 'b', reason: 'сменили с другого телефона');
    expect(after('a', 'a', null), 'a', reason: 'сервер поля не прислал');
  });

  testWidgets('все языки на 320 dp при шрифте 1.3 влезают', (tester) async {
    for (final lang in AppLanguage.values) {
      LocaleService.instance.setLanguage(lang);
      await pumpSheet(tester, PlusGate.locked, width: 320, scale: 1.3, canRemove: true);
      expect(tester.takeException(), isNull, reason: lang.name);
      expect(find.text('bannerRemove'), findsNothing, reason: lang.name);
      expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
    }
  });
}
