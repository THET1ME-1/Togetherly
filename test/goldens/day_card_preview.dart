// flutter test test/goldens/day_card_preview.dart → build/day-card/: виджет «Карта дня»
// во всех видах и заготовки превью для списка виджетов Android.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/day_card_widget.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/fortune/day_card_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _art = '/home/alelx/Projects/GitHub/togetherly-badges-hand/fortune/widget/out';

void main() {
  testWidgets('снимки', (tester) async {
    for (final f in ['Unbounded', 'Onest']) {
      await (FontLoader(f)..addFont(Future.value(ByteData.sublistView(File('assets/fonts/$f.ttf').readAsBytesSync())))).load();
    }
    ImageProvider img(String n) => MemoryImage(File('$_art/$n.webp').readAsBytesSync());
    final out = Directory('build/day-card')..createSync(recursive: true), t = DayCardAssets.builtin.tables;
    const card = DayCard(day: '2026-12-27', card: 'moon', line: 'Вечер будет лучше утра', deed: 'Напишите друг другу перед сном что-нибудь тёплое');
    const long = DayCard(day: '2026-12-27', card: 'rings', line: 'Обещания сегодня звучат серьёзно', deed: 'Пообещайте друг другу одну мелочь и сдержите её до вечера');
    final shots = <(String, Size, String, String, DayCard?, String)>[
      ('4x2_закрыта', const Size(338, 158), 'ny', 'b_ny', null, ''),
      ('4x2_открыта', const Size(338, 158), 'plain', 'b_sky', card, 'card/ru/moon'),
      ('4x2_длинный', const Size(290, 130), 'ny', 'b_ny', long, 'card/ru/rings'),
      ('4x2_высокий', const Size(360, 224), 'plain', 'b_koi', null, ''),
      ('2x2_закрыта', const Size(158, 158), 'plain', 'b_keys', null, ''),
      ('2x2_открыта', const Size(158, 158), 'ny', 'b_ny', card, 'card/ru/moon'),
      ('2x2_узкий', const Size(140, 200), 'plain', 'b_moth', null, ''),
    ];
    SharedPreferences.setMockInitialValues({});
    final lang = Platform.environment['LANG_CODE'] ?? 'ru';
    await tester.runAsync(() => LocaleService.instance.setLanguage(AppLanguage.byCode(lang)!));
    for (final (name, size, table, back, c, face) in shots) {
      final key = GlobalKey(), images = [img('back/$back'), if (face.isNotEmpty) img(face), img('tu_wow'), img('tu_look')];
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Onest'),
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: SizedBox.fromSize(
              size: size,
              child: Material(
                color: Colors.transparent,
                child: DayCardView(table: t[table]!, back: images[0], face: face.isEmpty ? null : images[1], card: c, tuWow: images[images.length - 2], tuLook: images.last),
              ),
            ),
          ),
        ),
      ));
      await tester.runAsync(() async {
        for (final i in images) {
          await precacheImage(i, key.currentContext!);
        }
      });
      await tester.pump();
      expect(tester.takeException(), isNull, reason: name);
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2.4);
        File('${out.path}/$name.png').writeAsBytesSync((await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }
  });
}
