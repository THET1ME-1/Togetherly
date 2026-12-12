import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/chat/auto_download.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/settings/chat_storage_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Чат в «Памяти телефона» — экран 10 макета.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocaleService.instance.setLanguage(AppLanguage.ru);
  });

  Future<void> pump(WidgetTester t, {double width = 390, double scale = 1}) async {
    t.view.physicalSize = Size(width * 3, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(scale)),
        child: const Scaffold(body: SingleChildScrollView(child: ChatStorageSection())),
      ),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('подписи по умолчанию как в макете', (t) async {
    await pump(t);
    expect(find.text('Месяц'), findsOneWidget);
    expect(find.text('Фото, видео, файлы до 100 МБ'), findsOneWidget);
    expect(find.text('Фото, видео до 15 МБ'), findsOneWidget);
    expect(find.text('Ничего, только по нажатию'), findsOneWidget);
    expect(find.text('Чётко · на мобильной сети экономно'), findsOneWidget);
  });

  testWidgets('срок хранения сохраняется', (t) async {
    await pump(t);
    await t.tap(find.text('Неделю'));
    await t.pumpAndSettle();
    expect((await AutoDownloadPrefs.load()).keep, KeepFor.week);
  });

  testWidgets('правило мобильной сети: вид и предел из листа', (t) async {
    await pump(t);
    await t.tap(find.text('По мобильной сети'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('auto-kind-file')));
    await t.tap(find.text('50 МБ'));
    await t.tap(find.text('Готово'));
    await t.pumpAndSettle();
    final p = await AutoDownloadPrefs.load();
    expect(p.mobile.kinds, {AutoKind.photo, AutoKind.video, AutoKind.file});
    expect(p.mobile.maxMb, 50);
    expect(find.text('Фото, видео, файлы до 50 МБ'), findsOneWidget);
  });

  testWidgets('качество отправки', (t) async {
    await pump(t);
    await t.tap(find.text('Качество фото и видео'));
    await t.pumpAndSettle();
    await t.tap(find.text('Всегда экономно'));
    await t.pumpAndSettle();
    expect((await AutoDownloadPrefs.load()).quality, SendQuality.economy);
  });

  testWidgets('320 точек, шрифт 1,3', (t) async {
    await pump(t, width: 320, scale: 1.3);
    expect(t.takeException(), isNull);
  });
}
