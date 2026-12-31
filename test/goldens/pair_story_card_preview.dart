// flutter test test/goldens/pair_story_card_preview.dart → build/pair-story/: плитка
// истории на главной. Слова — из stories.sample.json сервера, узор — мастерская.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/pair_story.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/widgets/story/pair_story_card_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('снимки', (tester) async {
    for (final f in ['Unbounded', 'Onest']) {
      await (FontLoader(f)..addFont(Future.value(ByteData.sublistView(File('assets/fonts/$f.ttf').readAsBytesSync())))).load();
    }
    SharedPreferences.setMockInitialValues({});
    final item = (jsonDecode(File('pocketbase/hotpath/stories.sample.json').readAsStringSync())['items'] as List).first as Map;
    final story = PairStory.fromMap({...item, 'page': 'v000000000000', 'when': 'now'})!;
    final pattern = MemoryImage(File('/home/alelx/Projects/GitHub/togetherly-badges-hand/stories/pack/card/y2026.webp').readAsBytesSync());
    final key = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(800, 900));
    Widget tile(String lang, double width, double scale, {bool letter = false}) => Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: SizedBox(width: width, child: PairStoryCardView(story: story, letter: letter, debugPattern: pattern, onTap: () {})),
          ),
        );
    for (final lang in ['ru', 'de']) {
      await tester.runAsync(() => LocaleService.instance.setLanguage(AppLanguage.byCode(lang)!));
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: const Color(0xFFFCF0EF),
            child: Material(
              color: Colors.transparent,
              child: Wrap(spacing: 24, runSpacing: 24, children: [tile(lang, 345, 1), tile(lang, 345, 1, letter: true), tile(lang, 272, 1.3), tile(lang, 345, 1.3)]),
            ),
          ),
        ),
      ));
      await tester.runAsync(() => precacheImage(pattern, key.currentContext!));
      await tester.pump();
      final image = await tester.runAsync(() => (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5));
      final png = await tester.runAsync(() => image!.toByteData(format: ui.ImageByteFormat.png));
      File('build/pair-story/$lang.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}
