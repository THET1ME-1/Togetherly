import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/watch_history_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/together/shared_video_sheet.dart';
import 'package:love_app/widgets/together/watch_home_blocks.dart';
import 'package:love_app/widgets/together/watch_plan_blocks.dart';

/// Блоки «Продолжить» и «Что посмотрим», листы ролика. Снимки —
/// `SHOT=1 flutter test test/widgets/watch_plan_blocks_test.dart`,
/// `build/watch-plan/`.
final bool shot = Platform.environment['SHOT'] == '1';

WatchEntry film(String id, String title, {int seconds = 0, bool planned = true}) => WatchEntry(
    id: id, url: 'https://rutube.ru/video/$id/', kind: 'rutube', title: title, thumb: '', seconds: seconds, length: 7200, planned: planned);

Future<void> font(String family, String path) async {
  final f = File(path);
  if (f.existsSync()) await (FontLoader(family)..addFont(f.readAsBytes().then(ByteData.sublistView))).load();
}

void main() {
  setUpAll(() async {
    await font('Onest', 'assets/fonts/Onest.ttf');
    await font('Unbounded', 'assets/fonts/Unbounded.ttf');
    await font('MaterialIcons',
        '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  });
  setUp(() => LocaleService.instance.setLanguage(AppLanguage.ru));

  final key = GlobalKey();

  Future<void> show(WidgetTester tester, Widget child, {double width = 393, double scale = 1}) async {
    tester.view.physicalSize = Size(width * 2, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final theme = buildAppTheme(kPalettes.firstWhere((p) => p.name == 'Розовая'), Brightness.light);
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ProfileTheme.data(theme.scheme!),
        builder: (context, app) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: app!),
        home: Scaffold(backgroundColor: theme.bgGradient.first, body: child),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> snap(WidgetTester tester, String name) async {
    if (!shot) return;
    await tester.runAsync(() async {
      final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('build/watch-plan').createSync(recursive: true);
      File('build/watch-plan/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Widget blocks({VoidCallback? onResume, void Function(WatchEntry)? onTap}) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          WatchResumeCard(entry: film('r', 'Очень длинное название фильма, которое не влезет', seconds: 4323, planned: false), onTap: onResume ?? () {}),
          const SizedBox(height: 10),
          const WatchSectionHeader(title: 'Что посмотрим', count: 2),
          WatchPlanStrip(
            items: [film('a', 'Достать ножи: стеклянная луковица, режиссёрская версия'), film('b', 'Душа')],
            onAdd: () {},
            onTap: onTap ?? (_) {},
          ),
        ],
      );

  for (final (width, scale) in [(393.0, 1.0), (320.0, 1.3)]) {
    testWidgets('блоки не вылезают: $width точек, шрифт $scale', (tester) async {
      await show(tester, blocks(), width: width, scale: scale);
      expect(tester.takeException(), isNull);
      expect(find.text('Продолжить · 1:12:03'), findsOneWidget);
      await snap(tester, 'blocks-${width.round()}');
    });
  }

  testWidgets('касания доходят', (tester) async {
    var resumed = 0;
    WatchEntry? tapped;
    await show(tester, blocks(onResume: () => resumed++, onTap: (e) => tapped = e));
    await tester.tap(find.byType(WatchResumeCard));
    await tester.tap(find.byKey(const ValueKey('watch-plan-a')));
    expect(resumed, 1);
    expect(tapped?.id, 'a');
  });

  testWidgets('в список кладётся только то, что играет комната', (tester) async {
    String? url;
    await show(tester, Builder(builder: (context) => TextButton(onPressed: () async => url = await showAddToPlanSheet(context), child: const Text('лист'))));
    await tester.tap(find.text('лист'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('watch-plan-link')), 'https://ozon.ru/product/1');
    await tester.tap(find.text('Добавить'));
    await tester.pumpAndSettle();
    expect(find.text('Такую ссылку комната не откроет'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('watch-plan-link')), 'youtu.be/dQw4w9WgXcQ');
    await tester.tap(find.text('Добавить'));
    await tester.pumpAndSettle();
    expect(url, 'https://youtu.be/dQw4w9WgXcQ');
  });

  for (final (width, scale) in [(393.0, 1.0), (320.0, 1.3)]) {
    testWidgets('лист «Поделиться»: $width точек, шрифт $scale', (tester) async {
      SharedVideoChoice? choice;
      await show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => choice = await showSharedVideoSheet(
              context,
              url: 'https://rutube.ru/video/0a1b/',
              preview: (_) async => {'title': 'Достать ножи: стеклянная луковица'},
            ),
            child: const Text('лист'),
          ),
        ),
        width: width,
        scale: scale,
      );
      await tester.tap(find.text('лист'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await snap(tester, 'share-${width.round()}');
      await tester.ensureVisible(find.byKey(const ValueKey('shared-video-later')));
      await tester.tap(find.byKey(const ValueKey('shared-video-later')));
      await tester.pumpAndSettle();
      expect(choice?.action, SharedVideoAction.later);
      expect(choice?.title, 'Достать ножи: стеклянная луковица');
    });
  }

  testWidgets('лист ролика из списка: три действия', (tester) async {
    PlanAction? action;
    await show(tester, Builder(builder: (context) => TextButton(onPressed: () async => action = await showPlanSheet(context, film('a', 'Душа')), child: const Text('лист'))), width: 320, scale: 1.3);
    await tester.tap(find.text('лист'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('plan-evening')));
    await tester.pumpAndSettle();
    expect(action, PlanAction.evening);
  });
}
