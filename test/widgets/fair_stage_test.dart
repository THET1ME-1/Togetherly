import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/fair.dart';
import 'package:love_app/screens/chest_screen.dart';
import 'package:love_app/services/chest_service.dart';
import 'package:love_app/services/fair_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/chest/chest_prize_image.dart';
import 'package:love_app/widgets/fair/fair_stage.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _json({String day = '2026-12-29', List<Map<String, dynamic>>? shelf, int left = 6}) => {
  'ok': true,
  'on': true,
  'day': day,
  'left': left,
  'free': left == 6,
  'shelf': shelf ?? [for (var i = 0; i < 9; i++) {'s': 0, 'key': 'frame_t$i', 'kind': 'frame', 'tier': 'common'}],
  'odds': [
    {'key': 'plus', 'kind': 'plus', 'weight': 0.3, 'tier': 'legendary'},
    {'key': 'frame_t0', 'kind': 'frame', 'weight': 999.7, 'tier': 'common'},
  ],
};

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'chest_sound': false});
    LocaleService.instance.setLanguage(AppLanguage.ru);
    ChestPrizeImage.debugArt = (p, side) => SizedBox.square(dimension: side, child: Text(p.key, style: const TextStyle(fontSize: 6)));
  });
  tearDown(() {
    ChestPrizeImage.debugArt = null;
    FairService.instance.debugSet(null);
  });

  test('ответ сервера: вещь, монеты, свёрток; закрытая ярмарка — null', () {
    final shelf = [
      {'s': 1, 'amount': 25},
      {'s': 2},
      for (var i = 0; i < 7; i++) {'s': 0, 'key': 'frame_t$i', 'kind': 'frame', 'tier': 'rare', if (i == 0) 'n': 1},
    ];
    final st = FairState.fromJson(_json(shelf: shelf))!;
    expect(st.cells[0].prize!.amount, 25);
    expect(st.cells[1].prize, isNull);
    expect(st.cells[2].fresh, isTrue);
    expect(st.free, isTrue);
    expect(FairState.fromJson({'ok': true, 'on': false}), isNull);
    expect(FairState.unknownGifts({'shelf': [{'s': 0, 'kind': 'gift', 'key': 'nope', 'tier': 'common'}]}), {'nope'});
  });

  test('после открытия страна без рекламы и день остаются', () {
    final before = FairState.fromJson({..._json(), 'noAd': true})!;
    final after = before.after(FairState.fromJson({..._json(left: 5), 'day': null})!);
    expect((after.noAd, after.day, after.left, after.free), (true, '2026-12-29', 5, false));
  });

  Future<void> phone(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('огонёк встаёт на месте, что назвал сервер; карточка меняет место', (tester) async {
    await phone(tester, const Size(390, 844));
    var st = FairState.fromJson(_json())!;
    FairPlay? play;
    var shown = 0, settled = 0, given = 0;
    late StateSetter redraw;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, set) {
        redraw = set;
        return FairStage(
          state: st,
          play: play,
          onOpen: () {},
          onBack: () {},
          onMore: () {},
          describe: (p) => ('Рамка', p.key, ''),
          extra: 'Надеть',
          onExtra: () async {
            given++;
            return true;
          },
          onShown: () => shown++,
          onSettled: () {
            settled++;
            final cells = [...st.cells]..[4] = const FairCell(FairSpot.parcel);
            set(() => st = FairState(cells: cells, left: 5, day: st.day));
          },
        );
      }),
    ));
    redraw(() => play = FairPlay(1, 4, st.cells[4].prize!));
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(shown, 1);
    expect(settled, 0);
    expect(find.text('ЗАВТРА'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('fair-extra')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect((given, settled), (1, 1));
    expect(find.text('ЗАВТРА'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('утро: ставни меняют прилавок, свёрток разворачивается', (tester) async {
    await phone(tester, const Size(390, 844));
    final old = [for (var i = 0; i < 9; i++) i == 0 ? {'s': 2} : {'s': 0, 'key': 'frame_t$i', 'kind': 'frame', 'tier': 'common'}];
    var st = FairState.fromJson(_json(shelf: old))!;
    late StateSetter redraw;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, set) {
        redraw = set;
        return FairStage(state: st, onOpen: () {}, onBack: () {}, onMore: () {}, describe: (p) => ('', p.key, ''));
      }),
    ));
    expect(find.text('ЗАВТРА'), findsOneWidget);
    redraw(() => st = FairState.fromJson(_json(day: '2026-12-30'))!);
    for (var i = 0; i < 45; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('ЗАВТРА'), findsNothing);
    expect(find.text('frame_t0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('на любом экране кнопки видны целиком', (tester) async {
    for (final (size, pad) in const [
      (Size(320, 568), EdgeInsets.only(top: 24, bottom: 48)),
      (Size(390, 844), EdgeInsets.only(top: 47, bottom: 34)),
      (Size(412, 915), EdgeInsets.only(top: 40, bottom: 24)),
      (Size(360, 640), EdgeInsets.only(top: 24)),
      (Size(820, 1180), EdgeInsets.only(top: 24, bottom: 20)),
    ]) {
      final f = fairFit(size, pad);
      expect(f.top + 34 * f.k, greaterThanOrEqualTo(pad.top), reason: '$size');
      expect(f.top + 853 * f.k, lessThanOrEqualTo(size.height - pad.bottom), reason: '$size');
      expect(f.left, greaterThanOrEqualTo(-.01), reason: '$size');
      expect(f.top - 90 * f.k, lessThanOrEqualTo(0), reason: 'навес до верха $size');
    }
  });

  testWidgets('открыта ярмарка — вместо сундуков прилавок, закрыта — сундуки', (tester) async {
    await phone(tester, const Size(390, 844));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
    final t = buildAppTheme(kPalettes.first, Brightness.light);
    Widget app(Key key) => MaterialApp(
      theme: ProfileTheme.data(t.scheme!),
      home: ChestScreen(key: key, theme: t, groupId: 'g', debugSeasons: const [], debugStash: const <ChestStashItem>[]),
    );
    FairService.instance.debugSet(FairState.fromJson(_json()));
    await tester.pumpWidget(app(const ValueKey(1)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(FairStage), findsOneWidget);
    expect(find.text('бесплатно'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Шансы и запас'), findsOneWidget);
    expect(find.text('0,03%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    FairService.instance.debugSet(null);
    await tester.pumpWidget(app(const ValueKey(2)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(FairStage), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
