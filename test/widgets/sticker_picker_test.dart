import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/chat_sticker.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/chat/attach/attach_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Вкладка «Стикеры» листа скрепки (16.12.2026, макет
/// https://claude.ai/artifact/FnZMxV61mcPeBoaiwmqu5N): плитки по три,
/// «Новые» отдельным разделом, метка «Плюс», без сети — «Повторить».
/// Снимок для сверки с макетом — `SHOT=1 flutter test
/// test/widgets/sticker_picker_test.dart` → `build/stickers/`. Картинки
/// берёт из мастерской, если она рядом.
const _workshop = '../togetherly-badges-hand/out_app_stickers';

List<ChatStickerInfo> _demo() => [
      const ChatStickerInfo(id: 'hello', names: {'ru': 'Привет!'}, isNew: true),
      const ChatStickerInfo(id: 'love', names: {'ru': 'Люблю тебя'}),
      const ChatStickerInfo(id: 'omw', names: {'ru': 'Еду!'}),
      const ChatStickerInfo(id: 'ok', names: {'ru': 'Ок, договорились'}),
      const ChatStickerInfo(id: 'tired', names: {'ru': 'Устал'}),
      const ChatStickerInfo(id: 'spoki', names: {'ru': 'Споки ноки'}),
      const ChatStickerInfo(id: 'laugh', names: {'ru': 'Хохочу'}),
      const ChatStickerInfo(id: 'grr', names: {'ru': 'Злюсь, но в шутку'}),
    ];

Widget _art(ChatStickerInfo s) {
  final f = File('$_workshop/${s.id}/still.png');
  return f.existsSync() ? Image.file(f, fit: BoxFit.contain) : const ColoredBox(color: Color(0x22000000));
}

Future<void> _loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  final loader = FontLoader(family)..addFont(file.readAsBytes().then(ByteData.sublistView));
  await loader.load();
}

void main() {
  final cs = ProfileTheme.schemeFor(AppThemes.pink);

  setUpAll(() async {
    await _loadFont('Onest', 'assets/fonts/Onest.ttf');
    await _loadFont('MaterialIcons', '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache'
        '/artifacts/material_fonts/MaterialIcons-Regular.otf');
  });

  setUp(() {
    LocaleService.instance.setLanguage(AppLanguage.ru);
    SharedPreferences.setMockInitialValues({});
    StickerCatalog.instance.failed.value = false;
    StickerCatalog.instance.debugForgetUsed();
    // Первый бесплатный эффект у всех потрачен: видны метки Togetherly+.
    StickerCatalog.instance.triedFx.value = {for (final s in _demo()) s.id};
    StickerCatalog.instance.stickers.value = _demo();
  });

  Future<GlobalKey> open(WidgetTester tester, {Size size = const Size(390, 844), double scale = 1, ValueChanged<ChatStickerInfo>? onPick, bool plus = false}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = size * 3;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ProfileTheme.data(cs),
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale), disableAnimations: true),
        child: Scaffold(
          backgroundColor: const Color(0x99000000),
          body: Align(
            alignment: Alignment.bottomCenter,
            child: RepaintBoundary(
              key: key,
              child: Material(
                color: cs.surfaceContainerHigh,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                child: Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 24),
                  child: AttachSheetTabs(
                    scheme: cs,
                    plus: plus,
                    attach: AttachSheetBody(scheme: cs, onPick: (_) {}),
                    onSticker: onPick ?? (_) {},
                    initialTab: 1,
                    debugStickerArt: _art,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    return key;
  }

  Future<void> shot(WidgetTester tester, GlobalKey key, String name) async {
    if (Platform.environment['SHOT'] != '1') return;
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await b.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
      Directory('build/stickers').createSync(recursive: true);
      File('build/stickers/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  testWidgets('новый первым в общей сетке, метка «Плюс» у платного эффекта, касание отдаёт стикер', (tester) async {
    ChatStickerInfo? got;
    StickerCatalog.instance.stickers.value = [..._demo().skip(1), _demo().first];
    final key = await open(tester, onPick: (s) => got = s);
    expect(tester.takeException(), isNull);
    expect(find.text('Новые'), findsNothing);
    expect(find.text('Стикеры Ту'), findsOneWidget);
    expect(find.text('Новый'), findsOneWidget);
    // «Привет!» в списке последний, а в сетке — первый.
    final hello = tester.getTopLeft(find.text('Привет!'));
    final love = tester.getTopLeft(find.text('Люблю тебя'));
    expect(hello.dx < love.dx && hello.dy == love.dy, isTrue);
    // Платные эффекты: love, omw, tired, grr; бесплатные hello, ok, spoki, laugh.
    expect(find.text('Togetherly+'), findsNWidgets(4));
    await shot(tester, key, 'sheet');
    await tester.tap(find.text('Люблю тебя'));
    expect(got?.id, 'love');
  });

  testWidgets('«Новый» пропадает, когда человек отправил стикер, и плитка встаёт на своё место', (tester) async {
    StickerCatalog.instance.stickers.value = [
      ..._demo().skip(1),
      _demo().first,
      const ChatStickerInfo(id: 'money', names: {'ru': 'Скинь денег'}, isNew: true),
    ];
    await open(tester);
    expect(find.text('Новый'), findsNWidgets(2));
    await tester.runAsync(() => StickerCatalog.instance.markUsed(['hello']));
    await tester.pump();
    // Второй новый ещё не отправляли — его плашка остаётся.
    expect(find.text('Новый'), findsOneWidget);
    final money = tester.getTopLeft(find.text('Скинь денег'));
    final love = tester.getTopLeft(find.text('Люблю тебя'));
    expect(money.dx < love.dx && money.dy == love.dy, isTrue);
  });

  testWidgets('использованный помнится после перезапуска приложения', (tester) async {
    await tester.runAsync(() => StickerCatalog.instance.markUsed(['hello']));
    StickerCatalog.instance.debugForgetUsed();
    await open(tester);
    expect(find.text('Новый'), findsNothing);
  });

  testWidgets('пока первый эффект не потрачен, метки Togetherly+ нет', (tester) async {
    StickerCatalog.instance.triedFx.value = {'love'};
    await open(tester);
    expect(find.text('Togetherly+'), findsOneWidget);
    StickerCatalog.instance.triedFx.value = {'love', 'omw'};
    await tester.pump();
    expect(find.text('Togetherly+'), findsNWidgets(2));
  });

  testWidgets('с Плюсом меток нет', (tester) async {
    await open(tester, plus: true);
    expect(find.text('Togetherly+'), findsNothing);
  });

  testWidgets('320 точек и шрифт 1,3: без переполнений', (tester) async {
    final key = await open(tester, size: const Size(320, 640), scale: 1.3);
    expect(tester.takeException(), isNull);
    await shot(tester, key, 'sheet_320');
  });

  testWidgets('без сети и без списка — строка и «Повторить»', (tester) async {
    StickerCatalog.instance.stickers.value = const [];
    StickerCatalog.instance.failed.value = true;
    await open(tester);
    expect(find.text('Стикеры не загрузились. Проверьте интернет'), findsOneWidget);
    expect(find.byKey(const ValueKey('sticker-retry')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
