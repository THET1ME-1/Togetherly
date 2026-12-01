import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/xmas_tree.dart';
import 'package:love_app/models/xmas_tree_geometry.dart';
import 'package:love_app/screens/xmas/xmas_tree_screen.dart';
import 'package:love_app/services/catalog_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/services/xmas_tree_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/avatar_widget.dart';
import 'package:love_app/widgets/xmas/toy_boxes.dart' show xtUnderBox;
import 'package:love_app/widgets/xmas/tree_stage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Касания по ёлке: игрушку берут в листе, вешают касанием по ветке, мимо хвои
/// не вешают, без игрушки в руке подсказывают взять её. Сервера в тесте нет,
/// поэтому повешенная игрушка откатывается со строкой «Не получилось» — так
/// видно, что запрос ушёл.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLanguage(AppLanguage.ru);
    CatalogService.instance.debugSetToys([
      XtToy.fromCatalog({'price': 30, 'sort': 1, 'data': {'key': 'red', 'cat': 'balls', 'src': 'coins', 'pick': 'xt_pick_red', 'tree': 'xt3toy_red', 'name': {'ru': 'Красный шар'}}})!,
    ]);
    XmasTreeService.instance.debugSet(
      group: 'g',
      season: 2026,
      me: 'me',
      state: const TreeState(owned: {'red': 2}, seasons: [2026]),
    );
  });

  Future<Rect> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final theme = buildAppTheme(kPalettes[0], Brightness.light);
    await tester.pumpWidget(MaterialApp(
      theme: ProfileTheme.themeFor(theme),
      home: XmasTreeScreen(theme: theme, groupId: 'g', season: 2026, partnerName: 'Дима'),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    return tester.getRect(find.byType(TreeStage));
  }

  Offset at(Rect r, double ux, double uy) => Offset(r.left + (ux + 8) / kXtSpan * r.width, r.top + (uy + 8) / kXtSpan * r.height);

  testWidgets('без игрушки в руке касание по ветке подсказывает взять игрушку', (tester) async {
    final r = await open(tester);
    await tester.tapAt(at(r, 50, 62));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Сначала возьмите игрушку в «Игрушках» внизу.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('игрушку из листа: мимо хвои не вешается, по ветке — уходит на сервер', (tester) async {
    final r = await open(tester);
    // снег и огонь крутятся без конца, поэтому ждём явно, а не до тишины
    await tester.tap(find.text('Игрушки').last);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Красный шар'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Красный шар: нажмите на ветку или перетащите'), findsOneWidget);

    // мимо хвои, но на экране: с 29.11.2026 ёлка крупнее, и угол её поля
    // уходит за левый край
    expect(xtCanHang('fir', 14, 40), isFalse);
    expect(r.left + (14 + 8) / kXtSpan * r.width, greaterThan(0));
    await tester.tapAt(at(r, 14, 40));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Сюда не повесить: нужна ветка.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));

    await tester.tapAt(at(r, 50, 62));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Не получилось. Проверь связь и попробуй ещё раз.'), findsOneWidget);
    expect(XmasTreeService.instance.state!.toys, isEmpty);
    await tester.pump(const Duration(seconds: 3));
  });

  // Снимок владельца 27.11.2026: удерживает повешенную игрушку, чтобы
  // передвинуть, — на месте ёлки серый прямоугольник (так выпущенная сборка
  // рисует упавший при постройке виджет).
  for (final hold in [Duration.zero, const Duration(milliseconds: 700)]) {
    testWidgets('повешенную игрушку тянут (удержание ${hold.inMilliseconds} мс) — сцена не падает', (tester) async {
      XmasTreeService.instance.debugSet(
        group: 'g',
        season: 2026,
        me: 'me',
        state: TreeState(
          toys: [TreeToy(id: 't1', toy: 'red', x: 48, y: 50, author: 'me', created: DateTime.utc(2026, 12, 3))],
          owned: const {'red': 2},
          seasons: const [2026],
        ),
      );
      final r = await open(tester);
      final g = await tester.startGesture(at(r, 48, 50));
      await tester.pump(hold);
      for (var i = 1; i <= 12; i++) {
        await g.moveBy(const Offset(4, 3));
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull, reason: 'сцена упала на шаге $i');
      }
      expect(find.byType(ErrorWidget), findsNothing);
      await g.up();
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 3));
    });
  }

  // Коробки под ёлкой (макет «Коробки под ёлкой», 29.11.2026).
  group('коробки под ёлкой', () {
    Future<void> tapBox(WidgetTester tester, String name) async {
      // по передней стенке: поле коробки выше её на место для крышки
      final r = tester.getRect(find.bySemanticsLabel(RegExp('«$name»')));
      await tester.tapAt(Offset(r.center.dx, r.bottom - r.height * 0.12));
      // присела → крышка (150 мс) → лист (520 мс) и его выезд
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('бирка считает игрушки раздела в запасе', (tester) async {
      await open(tester);
      expect(find.bySemanticsLabel('Коробка «Шары»: в запасе 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Коробка «Фигурки»: все на ёлке'), findsOneWidget);
      expect(find.bySemanticsLabel('Коробка «Ту»: все на ёлке'), findsOneWidget);
    });

    testWidgets('нажатие на коробку открывает лист на её разделе, «Мои»', (tester) async {
      await open(tester);
      await tapBox(tester, 'Шары');
      final balls = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Шары'));
      expect(balls.selected, isTrue);
      expect(find.text('Красный шар'), findsOneWidget);
      expect(find.text('×2'), findsOneWidget);
    });

    testWidgets('пустая коробка открывает «Ещё»: за монеты и из сундука', (tester) async {
      await open(tester);
      await tapBox(tester, 'Фигурки');
      final seg = tester.widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>));
      expect(seg.selected, {true});
      final figs = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Фигурки'));
      expect(figs.selected, isTrue);
    });

    // 01.12.2026: игрушку повесили на нижнюю ветку прямо за коробкой, и
    // нажатие по ней открывало коробку — «можно этого бедолагу как-нибудь
    // вытащить? Он не зацепляется, вместо него открывается коробка».
    Offset underBox() {
      for (var y = 100.0; y >= 70; y -= 0.5) {
        for (var x = 20.0; x <= 80; x += 0.5) {
          if (xtCanHang('fir', x, y) && xtUnderBox(Offset(x, y + 7))) return Offset(x, y);
        }
      }
      throw StateError('нет ветки за коробкой');
    }

    testWidgets('игрушку за коробкой можно взять: долгое нажатие открывает её, а не коробку', (tester) async {
      final p = underBox();
      XmasTreeService.instance.debugSet(
        group: 'g',
        season: 2026,
        me: 'me',
        state: TreeState(
          toys: [TreeToy(id: 't1', toy: 'red', x: p.dx, y: p.dy, author: 'me', created: DateTime.utc(2026, 12, 3))],
          owned: const {'red': 2},
          seasons: const [2026],
        ),
      );
      final r = await open(tester);
      await tester.longPressAt(at(r, p.dx, p.dy + 7));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Снять'), findsOneWidget);
      expect(find.byType(SegmentedButton<bool>), findsNothing);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('игрушка, брошенная за коробку, уходит в коробку, а не висит за ней', (tester) async {
      final p = underBox();
      XmasTreeService.instance.debugSet(
        group: 'g',
        season: 2026,
        me: 'me',
        state: TreeState(
          toys: [TreeToy(id: 't1', toy: 'red', x: 48, y: 50, author: 'me', created: DateTime.utc(2026, 12, 3))],
          owned: const {'red': 2},
          seasons: const [2026],
        ),
      );
      final r = await open(tester);
      final from = at(r, 48, 50 + 7), to = at(r, p.dx, p.dy + 7);
      final g = await tester.startGesture(from);
      for (var i = 1; i <= 20; i++) {
        await g.moveTo(Offset.lerp(from, to, i / 20)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('«Красный шар» снова в коробке.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('нижние ветки над коробками нажимаются: коробка ловит только себя', (tester) async {
      final r = await open(tester);
      // нижний ярус над коробкой «Фигурки»
      await tester.tapAt(at(r, 62, 80));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Сначала возьмите игрушку в «Игрушках» внизу.'), findsOneWidget);
      expect(find.byType(SegmentedButton<bool>), findsNothing);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  // 01.12.2026, владелец: «почему справа нет аватарок» — в шапке стояли буквы.
  testWidgets('в шапке аватарки обоих, а не буквы', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final theme = buildAppTheme(kPalettes[0], Brightness.light);
    await tester.pumpWidget(MaterialApp(
      theme: ProfileTheme.themeFor(theme),
      home: XmasTreeScreen(theme: theme, groupId: 'g', season: 2026, partnerName: 'Дима',
          partnerUid: 'p1', partnerAvatarUrl: 'pb://media/x/ava.jpg'),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    final avatars = tester.widgetList<AvatarWidget>(find.byType(AvatarWidget)).toList();
    expect(avatars.map((a) => a.uid), containsAll(['me', 'p1']));
    expect(avatars.firstWhere((a) => a.uid == 'p1').liveUrl, 'pb://media/x/ava.jpg');
    await tester.pump(const Duration(seconds: 3));
  });

  // 01.12.2026, владелец: «сделаешь функцию изменения размера ёлочных
  // игрушек на ёлке, удобно». Двумя пальцами прямо на ёлке и ползунком в
  // листе игрушки. Сервера в тесте нет: после отпускания размер
  // возвращается и всплывает «Не получилось» — так видно, что запрос ушёл.
  group('размер игрушки', () {
    setUp(() {
      XmasTreeService.instance.debugSet(
        group: 'g',
        season: 2026,
        me: 'me',
        state: TreeState(
          toys: [TreeToy(id: 't1', toy: 'red', x: 50, y: 50, author: 'me', created: DateTime.utc(2026, 12, 3))],
          owned: const {'red': 2},
          seasons: const [2026],
        ),
      );
    });
    double toyWidth(WidgetTester tester) => tester.getSize(find.byKey(const ValueKey('t1'))).width;

    testWidgets('двумя пальцами игрушка растёт на глазах', (tester) async {
      final r = await open(tester);
      final before = toyWidth(tester);
      final c = at(r, 50, 50 + 7);
      final a = await tester.startGesture(c - const Offset(10, 0), pointer: 1);
      final b = await tester.startGesture(c + const Offset(10, 0), pointer: 2);
      await tester.pump(const Duration(milliseconds: 50));
      for (var i = 1; i <= 10; i++) {
        await a.moveBy(const Offset(-3, 0));
        await b.moveBy(const Offset(3, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(toyWidth(tester), greaterThan(before * 1.3));
      expect(tester.takeException(), isNull);
      await a.up();
      await b.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Не получилось. Проверь связь и попробуй ещё раз.'), findsOneWidget);
      expect(toyWidth(tester), closeTo(before, 0.5));
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('тащил одним пальцем, положил второй — игрушка не снимается, а растягивается', (tester) async {
      final r = await open(tester);
      final before = toyWidth(tester);
      final c = at(r, 50, 50 + 7);
      final a = await tester.startGesture(c, pointer: 1);
      for (var i = 0; i < 4; i++) {
        await a.moveBy(const Offset(2, 1));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final b = await tester.startGesture(c + const Offset(24, 0), pointer: 2);
      await tester.pump(const Duration(milliseconds: 16));
      // первые шаги уходят на порог распознавателя, растягивать он начинает после
      for (var i = 0; i < 20; i++) {
        await b.moveBy(const Offset(4, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(XmasTreeService.instance.state!.toys.map((t) => t.id), ['t1']);
      expect(toyWidth(tester), greaterThan(before * 1.2));
      // убрал второй палец, первым повёл в сторону — игрушка не уезжает с ветки
      await b.up();
      await tester.pump(const Duration(milliseconds: 16));
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-12, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(XmasTreeService.instance.state!.toys.map((t) => t.id), ['t1']);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('лист с ползунком влезает в 320 точек со шрифтом 1,3', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = buildAppTheme(kPalettes[0], Brightness.light);
      await tester.pumpWidget(MaterialApp(
        theme: ProfileTheme.themeFor(theme),
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!),
        home: XmasTreeScreen(theme: theme, groupId: 'g', season: 2026, partnerName: 'Дима'),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.longPressAt(at(tester.getRect(find.byType(TreeStage)), 50, 50 + 7));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('Размер можно менять и двумя пальцами прямо на ёлке.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('в листе игрушки ползунок «Размер» меняет её на ёлке', (tester) async {
      final r = await open(tester);
      final before = toyWidth(tester);
      await tester.longPressAt(at(r, 50, 50 + 7));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Размер'), findsOneWidget);
      final g = await tester.startGesture(tester.getCenter(find.byType(Slider)));
      await tester.pump(const Duration(milliseconds: 50));
      await g.moveBy(const Offset(120, 0));
      await tester.pump(const Duration(milliseconds: 50));
      expect(toyWidth(tester), greaterThan(before * 1.15));
      await g.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Не получилось. Проверь связь и попробуй ещё раз.'), findsOneWidget);
      expect(toyWidth(tester), closeTo(before, 0.5));
      await tester.pump(const Duration(seconds: 3));
    });
  });
}
