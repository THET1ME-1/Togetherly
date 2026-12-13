// Снимки аватара на глаз: `flutter test test/goldens/avatar_preview.dart` →
// build/avatar/*.png. Рисует та же [AvatarArt], что кладёт картинку пары в
// виджет «Дни вместе».
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/avatar_look.dart';
import 'package:love_app/services/avatar_art.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> save(String name, AvatarLook me, AvatarLook partner) async {
    final png = await AvatarArt.couplePng(me, partner);
    final f = File('build/avatar/$name.png')..createSync(recursive: true);
    f.writeAsBytesSync(png);
  }

  testWidgets('пары', (t) async {
    await t.runAsync(() async {
      await save('default_mf', AvatarLook.defaultFor('male'), AvatarLook.defaultFor('female'));
      await save('default_ff', AvatarLook.defaultFor('female'), AvatarLook.defaultFor('female').copyWith(skin: 4, hair: 'f3b2', hairColor: kAvatarHairColors[0]));
      await save(
        'dressed',
        AvatarLook.defaultFor('female').copyWith(
          hair: 'f1b1', top: 'shirt', clothColor: kAvatarClothColors[4],
          acc: const ['glasses', 'hoop'], pos: const {'glasses': AccPos(r: -8, s: 1.1)}),
        AvatarLook.defaultFor('male').copyWith(top: 'hoodie', acc: const ['kiss'], eyeShape: 'n5', eyeColor: const Color(0xFF3F8F9E)),
      );
      // самые широкие: чёлка вперёд с пучком и кудрявая мужская — целиком в кадре
      await save('widest', AvatarLook.defaultFor('female').copyWith(hair: 'f1b3'),
          AvatarLook.defaultFor('male').copyWith(hair: 'w4b7'));
      await save('male_all_1', AvatarLook.defaultFor('male').copyWith(hair: 'f7b7'),
          AvatarLook.defaultFor('male').copyWith(hair: 'w3b7', hairColor: kAvatarHairColors[3]));
      await save('male_all_2', AvatarLook.defaultFor('male').copyWith(hair: 'w1b7', hairColor: kAvatarHairColors[4]),
          AvatarLook.defaultFor('male').copyWith(hair: 'w5b7', hairColor: kAvatarHairColors[0]));
    });
  });
}
