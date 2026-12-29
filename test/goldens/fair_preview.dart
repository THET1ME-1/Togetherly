import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/dict_strings.dart' show trKey;
import 'package:love_app/models/chest.dart';
import 'package:love_app/models/fair.dart';
import 'package:love_app/services/fair_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/chest/chest_home_card.dart';
import 'package:love_app/widgets/chest/chest_prize_image.dart';
import 'package:love_app/widgets/fair/fair_stage.dart';
import 'package:love_app/widgets/fortune/fortune_tabs.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Прилавок ярмарки для глаз, вещи — из мастерской. Имя без `_test`:
/// `flutter test test/goldens/fair_preview.dart` → `build/fair/*.png`.
void main() {
  final home = Platform.environment['HOME'];
  final shop = '$home/Projects/GitHub/togetherly-badges-hand/fortune/stallpack';
  const goods = ['igloo', 'beanie', 'moon', 'ribbon', 'jar', 'santa', 'skates', 'cane', 'ushanka'];

  testWidgets('прилавок', (tester) async {
    for (final (f, p) in [
      ('Onest', 'assets/fonts/Onest.ttf'),
      ('Unbounded', 'assets/fonts/Unbounded.ttf'),
      ('MaterialIcons', '$home/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'),
    ]) {
      await tester.runAsync(() => (FontLoader(f)..addFont(File(p).readAsBytes().then(ByteData.sublistView))).load());
    }
    SharedPreferences.setMockInitialValues({'chest_sound': false});
    ChestPrizeImage.debugArt = (p, side) => p.kind == ChestPrizeKind.coins
        ? Image.asset('assets/images/icons/coin.webp', width: side * 1.2, height: side * 1.2)
        : Image.file(File('$shop/i_${p.kind == ChestPrizeKind.plus ? 'plus' : p.key.replaceFirst('frame_', '')}.webp'), width: side, height: side, fit: BoxFit.contain);
    FairCell item(int i) => FairCell(FairSpot.item, prize: ChestPrize(key: 'frame_${goods[i]}', kind: ChestPrizeKind.frame, weight: 0, tier: ChestTier.common));
    const coins = FairCell(FairSpot.coins, prize: ChestPrize(key: 'coins10', kind: ChestPrizeKind.coins, amount: 10, weight: 0, tier: ChestTier.common));
    const parcel = FairCell(FairSpot.parcel);
    final fresh = FairState(cells: [for (var i = 0; i < 9; i++) item(i)], left: 6, free: true, day: 'a');
    final later = FairState(cells: [parcel, item(1), coins, item(3), parcel, item(5), item(6), coins, parcel], left: 2, day: 'a');
    final out = Directory('build/fair')..createSync(recursive: true);

    Future<void> shot(String name, Size size, EdgeInsets pad, FairState st, {String? hint = 'fr.free', FairPlay? play, String? extra, bool look = false, AppLanguage lang = AppLanguage.ru, bool can = true}) async {
      LocaleService.instance.setLanguage(lang);
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      final key = GlobalKey();
      FairPlay? now;
      late StateSetter redraw;
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        debugShowCheckedModeBanner: false,
        home: MediaQuery(
          data: MediaQueryData(size: size, padding: pad, viewPadding: pad, devicePixelRatio: 2),
          child: RepaintBoundary(
            key: key,
            child: StatefulBuilder(builder: (context, set) {
              redraw = set;
              return Scaffold(
                body: FairStage(
                  state: st,
                  play: now,
                  canOpen: can,
                  hint: hint == null ? null : trKey(hint),
                  onOpen: () {},
                  onBack: () {},
                  onMore: () {},
                  moreDot: !can,
                  describe: (p) => (trKey('fr.gift'), 'Иглу на двоих', 'Можно оставить себе или подарить'),
                  extra: extra,
                  onExtra: () async => true,
                  plusText: 'Навсегда 0,03%, на неделю 0,3%',
                  tabs: Theme(
                    data: ThemeData(colorScheme: const ColorScheme.dark(surfaceContainerHighest: Color(0xE62A0C18), onSurface: Color(0xFFFFECCB), inverseSurface: Color(0xFFF0BF62), onInverseSurface: Color(0xFF3D1420))),
                    child: Center(child: FortuneTabs(chest: trKey('fr.title'), fortune: trKey('ft.title'), telling: false, dot: false, onFortune: () {})),
                  ),
                ),
              );
            }),
          ),
        ),
      ));
      Future<void> settle(int n) async {
        for (var i = 0; i < n; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await settle(8);
      if (play != null) {
        redraw(() => now = play);
        await settle(90);
      }
      if (look) {
        await tester.tapAt(Offset(size.width / 5.4, size.height * .49));
        await settle(10);
      }
      await tester.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
        File('${out.path}/$name.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
      await tester.pumpWidget(const SizedBox());
    }

    const p390 = EdgeInsets.only(top: 40, bottom: 24);
    await shot('1_start', const Size(390, 844), p390, fresh);
    await shot('2_later', const Size(390, 844), p390, later, hint: 'fr.ad');
    await shot('3_win', const Size(390, 844), p390, fresh, play: FairPlay(1, 0, fresh.cells[0].prize!), extra: trKey('chestGive'));
    await shot('4_parcel', const Size(390, 844), p390, later, hint: 'fr.ad', look: true);
    await shot('5_small', const Size(320, 568), const EdgeInsets.only(top: 24, bottom: 0), later, hint: 'fr.jar', lang: AppLanguage.de);
    await shot('6_tall', const Size(412, 915), p390, later, hint: null, can: false, lang: AppLanguage.uk);
    await shot('7_tablet', const Size(820, 1180), const EdgeInsets.only(top: 24, bottom: 20), fresh, lang: AppLanguage.zh);

    // блок на главной
    LocaleService.instance.setLanguage(AppLanguage.ru);
    FairService.instance.debugSet(later);
    tester.view.physicalSize = const Size(780, 340);
    final t = buildAppTheme(kPalettes.first, Brightness.light);
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      theme: ProfileTheme.data(t.scheme!),
      home: RepaintBoundary(key: key, child: Material(child: Padding(padding: const EdgeInsets.all(12), child: ChestHomeCard(theme: t, groupId: 'g')))),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      File('${out.path}/8_home.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
    ChestPrizeImage.debugArt = null;
    FairService.instance.debugSet(null);
    tester.view.reset();
  });
}
