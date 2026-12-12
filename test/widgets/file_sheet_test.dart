import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/chat/chat_attach_flow.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/chat/attach/file_sheet.dart';

/// Лист «Файл» — экран 4 макета.
void main() {
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));
  const mb = 1024 * 1024;

  Future<Future<FileSheetResult?> Function()> open(WidgetTester t,
      {List<ChatPickedFile> files = const [], List<ChatPickedFile> photos = const [], double width = 390, double scale = 1}) async {
    FileSheetResult? res;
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
                res = await showFileSheet(ctx, fileMb: 200, pickFiles: () async => files, pickPhotos: () async => photos);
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
    return () async => done ? res : null;
  }

  testWidgets('выбор, счёт с весом, убрать, отправить с подписью', (t) async {
    final result = await open(t, files: [
      (path: '/a.pdf', name: 'Договор аренды.pdf', size: (1.2 * mb).round()),
    ], photos: [
      (path: '/b.heic', name: 'IMG_4821.HEIC', size: (10.2 * mb).round()),
      (path: '/c.jpg', name: 'IMG_1.jpg', size: mb),
    ]);
    expect(find.text('Один файл — до 200 МБ. Больше — через облако ссылкой.'), findsOneWidget);
    await t.tap(find.text('Из файлов'));
    await t.pumpAndSettle();
    await t.tap(find.text('Фото без сжатия'));
    await t.pumpAndSettle();
    // От десяти единиц подпись размера — целыми (storageSizeLabel).
    expect(find.text('ВЫБРАНО 3 · 12 МБ'), findsOneWidget);
    expect(find.text('10 МБ · уйдёт оригиналом'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('file-remove-/c.jpg')));
    await t.pumpAndSettle();
    expect(find.text('ВЫБРАНО 2 · 11 МБ'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Документы');
    await t.tap(find.byKey(const ValueKey('file-send')));
    await t.pumpAndSettle();
    final r = await result();
    expect(r!.files.map((f) => f.name), ['Договор аренды.pdf', 'IMG_4821.HEIC']);
    expect(r.caption, 'Документы');
  });

  testWidgets('больше предела — помечен и не уходит', (t) async {
    final result = await open(t, files: [
      (path: '/big.zip', name: 'big.zip', size: 300 * mb),
      (path: '/ok.pdf', name: 'ok.pdf', size: mb),
    ]);
    await t.tap(find.text('Из файлов'));
    await t.pumpAndSettle();
    expect(find.text('300 МБ · больше предела, не уйдёт'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('file-send')));
    await t.pumpAndSettle();
    expect((await result())!.files.map((f) => f.name), ['ok.pdf']);
  });

  testWidgets('пусто — отправить нечего', (t) async {
    await open(t);
    final send = t.widget<GestureDetector>(find.byKey(const ValueKey('file-send')));
    expect(send.onTap, isNull);
  });

  testWidgets('320 точек, шрифт 1,3', (t) async {
    await open(t, width: 320, scale: 1.3, files: [
      (path: '/a.pdf', name: 'Очень длинное название договора аренды квартиры.pdf', size: mb),
    ]);
    await t.tap(find.text('Из файлов'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
