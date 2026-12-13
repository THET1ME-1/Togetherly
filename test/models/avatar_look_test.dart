import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/avatar_look.dart';

void main() {
  group('сохранение', () {
    test('всё переживает запись и чтение', () {
      final a = AvatarLook.defaultFor('female').copyWith(
        hair: 'f3b5',
        hairColor: const Color(0xFF123456),
        eyeColor: kAvatarEyeColors[8],
        top: 'stand',
        clothColor: const Color(0xFFABCDEF),
        brow: 'thin',
        mouth: false,
        acc: const ['glasses', 'hoop'],
        pos: const {'glasses': AccPos(x: 0.05, y: -0.02, r: 12, s: 1.3, f: true)},
      );
      final b = AvatarLook.fromJson(a.toJson());
      expect(b, a);
      expect(b.pos['glasses']!.f, isTrue);
    });

    test('мусор и незнакомые вещи не ломают чтение', () {
      final b = AvatarLook.fromJson({
        'v': 1, 'skin': 99, 'hair': 'f9b9', 'top': 'кимоно', 'eye': 'n77',
        'acc': ['glasses', 'шляпа', 3], 'hc': 'зелёный',
      });
      expect(b.skin, inInclusiveRange(0, kAvatarSkins.length - 1));
      expect(kAvatarHairs.containsKey(b.hair), isTrue);
      expect(b.top, isNull);
      expect(b.eyeShape, isNull);
      expect(b.acc, ['glasses']);
    });

    test('пустое — не аватар', () {
      expect(AvatarLook.tryParse(null), isNull);
      expect(AvatarLook.tryParse(''), isNull);
      expect(AvatarLook.tryParse('{не json'), isNull);
    });
  });

  group('слои', () {
    List<String> assets(AvatarLook l) => avatarLayers(l).map((e) => e.asset).toList();

    test('кожа снизу, очки сверху, серьги под волосами', () {
      final l = AvatarLook.defaultFor('female').copyWith(acc: const ['glasses', 'hoop', 'kiss']);
      final a = assets(l);
      expect(a.first, startsWith('skin_'));
      expect(a.last, 'acc_glasses');
      final hairFill = a.indexWhere((x) => x.endsWith('_fill') && x.startsWith('hair_'));
      expect(a.indexOf('acc_hoop'), lessThan(hairFill));
      expect(a.indexOf('acc_kiss'), lessThan(hairFill));
      expect(a.indexWhere((x) => x.startsWith('hair_') && x.endsWith('_lines')), greaterThan(hairFill));
    });

    test('у прежних глаз своей брови нет, без рта — нет рта', () {
      final l = AvatarLook.defaultFor('female').copyWith(eyeShape: null, clearEyeShape: true, mouth: false);
      final a = assets(l);
      expect(a.any((x) => x.startsWith('brow_')), isFalse);
      expect(a.contains('mouth'), isFalse);
      expect(a.contains('blush'), isTrue);
      expect(a.any((x) => RegExp(r'^eye_[0-4]$').hasMatch(x)), isTrue);
    });

    test('новые глаза: белок, полоска цветом глаз, зрачок тёмный', () {
      final l = AvatarLook.defaultFor('female').copyWith(eyeShape: 'n5', eyeColor: const Color(0xFF00AA00));
      final layers = avatarLayers(l);
      final front = layers.firstWhere((e) => e.asset == 'eye_n5_front');
      final iris = layers.firstWhere((e) => e.asset == 'eye_n5_iris');
      expect(front.tint, const Color(0xFF00AA00));
      expect(iris.tint, kAvatarPupil);
      expect(layers.firstWhere((e) => e.asset == 'eye_n5_white').tint, isNull);
    });
  });

  group('что платное', () {
    test('быть собой — бесплатно', () {
      for (var s = 0; s < kAvatarSkins.length; s++) {
        expect(avatarItemPrice(AvatarItem.skin(s)).kind, PriceKind.free);
      }
      expect(avatarItemPrice(const AvatarItem.hair('f3b2')).kind, PriceKind.free);
      expect(avatarItemPrice(const AvatarItem.acc('cross')).kind, PriceKind.free);
      expect(avatarItemPrice(const AvatarItem.top('tee')).kind, PriceKind.free);
    });

    test('нарядиться — за монеты, свой цвет — с Плюсом, поцелуй — подарок', () {
      expect(avatarItemPrice(const AvatarItem.hair('f3b1')).kind, PriceKind.coins);
      expect(avatarItemPrice(const AvatarItem.top('stand')).coins, greaterThan(0));
      expect(avatarItemPrice(const AvatarItem.acc('glasses')).kind, PriceKind.coins);
      expect(avatarItemPrice(const AvatarItem.acc('kiss')).kind, PriceKind.gift);
      expect(avatarItemPrice(AvatarItem.hairColor(const Color(0xFF00FF00))).kind, PriceKind.plus);
      expect(avatarItemPrice(AvatarItem.hairColor(kAvatarHairColors[0])).kind, PriceKind.free);
      expect(avatarItemPrice(AvatarItem.hairColor(kAvatarHairColors[6])).kind, PriceKind.plus);
    });

    test('неоплаченное: купленное и Плюс снимают своё', () {
      final l = AvatarLook.defaultFor('female').copyWith(
        hair: 'f2b3', top: 'stand', acc: const ['glasses'], hairColor: const Color(0xFF00FF00));
      final none = unpaidItems(l, owned: const {}, plus: false);
      expect(none.map((e) => e.featureKey), containsAll(['ava:back_b3', 'ava:top_stand', 'ava:acc_glasses']));
      expect(none.any((e) => e.kind == PriceKind.plus), isTrue);
      final paid = unpaidItems(l, owned: const {'ava:back_b3', 'ava:top_stand', 'ava:acc_glasses'}, plus: true);
      expect(paid, isEmpty);
    });

    test('поцелуй, подаренный партнёром, носится', () {
      final l = AvatarLook.defaultFor('female').copyWith(acc: const ['kiss']);
      expect(unpaidItems(l, owned: const {}, plus: false).single.kind, PriceKind.gift);
      expect(unpaidItems(l, owned: const {'ava:acc_kiss'}, plus: false), isEmpty);
    });
  });

  test('пара на виджете: я слева отражён, партнёр справа', () {
    final r = coupleRects(const Size(1024, 465));
    expect(r.me.left, 0);
    expect(r.partner.right, closeTo(1024, 0.01));
    expect(r.me.width, r.partner.width);
    expect(r.me.bottom, greaterThan(465));
  });
}
