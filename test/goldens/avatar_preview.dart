// Снимки «Дней вместе» на глаз: `flutter test test/goldens/avatar_preview.dart`
// → build/avatar/rooms_*.png и ava_*.png. Комнатки рисует та же
// [DaysRoomsView], что превью в приложении; аватары для натива — [AvatarArt].
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/avatar_look.dart';
import 'package:love_app/services/avatar_art.dart';
import 'package:love_app/widgets/avatar/days_rooms_view.dart';

Future<void> _font(String family, String path) async {
  final loader = FontLoader(family)..addFont(File(path).readAsBytes().then(ByteData.sublistView));
  await loader.load();
}

void main() {
  setUpAll(() async {
    await _font('Onest', 'assets/fonts/Onest.ttf');
    await _font('Unbounded', 'assets/fonts/Unbounded.ttf');
    await _font('MaterialIcons', '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  });

  final girl = AvatarLook.defaultFor('female').copyWith(
      hair: 'f1b1', top: 'shirt', clothColor: kAvatarClothColors[4],
      acc: const ['glasses', 'hoop'], pos: const {'glasses': AccPos(r: -8, s: 1.1)});
  final guy = AvatarLook.defaultFor('male').copyWith(top: 'hoodie', eyeShape: 'n5', eyeColor: const Color(0xFF3F8F9E));

  Future<void> shoot(WidgetTester t, String name, Widget child,
      {Size size = const Size(338, 158), Brightness b = Brightness.light, Color bg = const Color(0xFF123A3C)}) async {
    t.view.physicalSize = Size(size.width * 3, size.height * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: b),
      home: RepaintBoundary(key: key, child: Material(color: bg, child: Center(child: child))),
    ));
    for (var i = 0; i < 3; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 700)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.runAsync(() async {
      final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 3);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      File('build/avatar/$name.png')..createSync(recursive: true)..writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  DaysRoomsView rooms(AvatarLook me, AvatarLook partner, Color a, Color b, {Widget? p1, Widget? p2, double aspect = 338 / 158}) =>
      DaysRoomsView(
        me: me,
        partner: partner,
        myWall: a,
        partnerWall: b,
        days: '802',
        unit: 'дня',
        caption: '2 года вместе',
        since: 'С 2 октября 2024',
        myPhoto: p1,
        partnerPhoto: p2,
        aspectRatio: aspect,
      );

  testWidgets('комнатки: тема', (t) => shoot(t, 'rooms_theme', rooms(girl, guy, const Color(0xFFFEEAF1), const Color(0xFFFFDDB4))));
  testWidgets('комнатки: широкие причёски', (t) => shoot(t, 'rooms_widest',
      rooms(AvatarLook.defaultFor('female').copyWith(hair: 'f1b3'), AvatarLook.defaultFor('male').copyWith(hair: 'w4b7'), const Color(0xFFCFE3FB), const Color(0xFFE2D6FA))));
  testWidgets('комнатки: тёмная', (t) => shoot(t, 'rooms_dark',
      rooms(girl, AvatarLook.defaultFor('male').copyWith(hair: 'w1b7'), const Color(0xFF4A2533), const Color(0xFF24463A)), b: Brightness.dark));
  testWidgets('комнатки: высокий 4×2', (t) => shoot(t, 'rooms_tall', rooms(girl, guy, const Color(0xFFFFFFFF), const Color(0xFF26262B), aspect: 360 / 224), size: const Size(360, 224)));
  testWidgets('комнатки: фото', (t) => shoot(t, 'rooms_photos', rooms(girl, guy, const Color(0xFFFEEAF1), const Color(0xFFFFDDB4),
      p1: const ColoredBox(color: Color(0xFFB98A6E)), p2: const ColoredBox(color: Color(0xFF6E8AB9)))));

  // Картинка для каталога виджетов Android (`res/drawable-nodpi/days_rooms_preview.webp`).
  testWidgets('превью для каталога', (t) => shoot(t, 'rooms_catalog',
      rooms(girl, guy, const Color(0xFFFEEAF1), const Color(0xFFFFDDB4)), bg: const Color(0x00000000)));

  testWidgets('аватары для натива', (t) async {
    await t.runAsync(() async {
      File('build/avatar/ava_me.png')..createSync(recursive: true)..writeAsBytesSync(await AvatarArt.avatarPng(girl, flip: true));
      File('build/avatar/ava_partner.png').writeAsBytesSync(await AvatarArt.avatarPng(guy, flip: false));
    });
  });
}
