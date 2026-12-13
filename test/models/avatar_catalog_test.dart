import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/avatar_catalog.dart';

Map<String, dynamic> _row(String id, Map<String, dynamic> data, {int price = 0, int sort = 500}) =>
    {'id': id, 'kind': 'ava_item', 'price': price, 'sort': sort, 'enabled': true, 'data': data};

void main() {
  late AvatarCatalog cat;
  setUp(() => cat = AvatarCatalog.forTest());

  group('вшитые вещи', () {
    test('все нынешние разделы на месте и в прежнем порядке', () {
      expect(cat.items('front').map((i) => i.key), ['f1', 'f2', 'f3', 'f4', 'f5', 'f6']);
      expect(cat.items('male').map((i) => i.key), ['w5b7', 'f8b7', 'f7b7', 'w3b7', 'w4b7', 'w1b7']);
      expect(cat.items('acc').map((i) => i.key), contains('glasses'));
      expect(cat.items('eye').first.key, 'old');
    });

    test('цены прежние: затылок 40, вещь 30, украшение 20, поцелуй — подарок', () {
      expect(cat.find('back', 'b1')!.price, 40);
      expect(cat.find('back', 'b2')!.price, 0);
      expect(cat.find('top', 'hoodie')!.price, 30);
      expect(cat.find('acc', 'glasses')!.price, 20);
      expect(cat.find('acc', 'kiss')!.gift, isTrue);
    });

    test('ключи владения прежние — выпущенные сборки покупают по ним', () {
      expect(cat.find('back', 'b3')!.featureKey, 'ava:back_b3');
      expect(cat.find('top', 'stand')!.featureKey, 'ava:top_stand');
      expect(cat.find('acc', 'hoop')!.featureKey, 'ava:acc_hoop');
      expect(cat.find('male', 'f8b7')!.featureKey, 'ava:hair_f8b7');
    });

    test('у очков точка вращения и место поверх волос', () {
      final g = cat.find('acc', 'glasses')!;
      expect(g.overHair, isTrue);
      expect(g.origin, const Offset(0.30, 0.52));
      expect(cat.find('acc', 'hoop')!.overHair, isFalse);
    });
  });

  group('записи каталога', () {
    test('новая причёска добавляется со своими слоями и названием', () {
      cat.setRemote([
        AvatarCatalogItem.fromCatalog(_row('ava_hair_f9b7', {
          'slot': 'male',
          'key': 'f9b7',
          'name': {'ru': 'Завиток', 'en': 'Curl'},
          'layers': {'fill': 'https://x/f.webp', 'lines': 'https://x/l.webp'},
        }, sort: 15))!,
      ]);
      final keys = cat.items('male').map((i) => i.key).toList();
      expect(keys, contains('f9b7'));
      expect(keys.indexOf('f9b7'), 2, reason: 'порядок по sort: между 10 и 20');
      expect(cat.find('male', 'f9b7')!.nameFor('ru'), 'Завиток');
      expect(cat.find('male', 'f9b7')!.nameFor('de'), 'Curl', reason: 'нет языка — английский');
      expect(cat.hairLayerUrl('f9b7', 'fill'), 'https://x/f.webp');
    });

    test('запись правит вшитую: цена и название, слои вшитые остаются', () {
      cat.setRemote([
        AvatarCatalogItem.fromCatalog(_row('ava_top_tee', {'slot': 'top', 'key': 'tee', 'name': {'ru': 'Футболка+'}}, price: 25))!,
      ]);
      final tee = cat.find('top', 'tee')!;
      expect(tee.price, 25);
      expect(tee.nameFor('ru'), 'Футболка+');
      expect(cat.layerUrl('top', 'tee', 'fill'), isNull, reason: 'нет слоёв в записи — вшитые картинки');
    });

    test('скрытая вещь уходит из выбора, но рисуется у тех, кто её носит', () {
      cat.setRemote([AvatarCatalogItem.fromCatalog(_row('ava_acc_tongue', {'slot': 'acc', 'key': 'tongue', 'hidden': true}))!]);
      expect(cat.items('acc').map((i) => i.key), isNot(contains('tongue')));
      expect(cat.find('acc', 'tongue'), isNotNull);
    });

    test('сочетание чёлки и затылка: слой ищется в затылке, потом в чёлке', () {
      cat.setRemote([
        AvatarCatalogItem.fromCatalog(_row('ava_back_b8', {'slot': 'back', 'key': 'b8', 'layers': {'f1_fill': 'https://x/f1b8.webp'}}))!,
        AvatarCatalogItem.fromCatalog(_row('ava_front_f9', {'slot': 'front', 'key': 'f9', 'layers': {'b8_fill': 'https://x/f9b8.webp', 'b1_fill': 'https://x/f9b1.webp'}}))!,
      ]);
      expect(cat.hairLayerUrl('f1b8', 'fill'), 'https://x/f1b8.webp');
      expect(cat.hairLayerUrl('f9b8', 'fill'), 'https://x/f9b8.webp');
      expect(cat.hairLayerUrl('f9b1', 'fill'), 'https://x/f9b1.webp');
      expect(cat.hairLayerUrl('f1b1', 'fill'), isNull, reason: 'вшитая — из сборки');
      expect(cat.knowsHair('f9b8'), isTrue);
      expect(cat.knowsHair('f9b9'), isFalse);
    });

    test('мусор в записи не роняет разбор', () {
      expect(AvatarCatalogItem.fromCatalog({'id': 'x', 'data': 'нет'}), isNull);
      expect(AvatarCatalogItem.fromCatalog(_row('ava_x', {'slot': 'wings', 'key': 'a'})), isNull, reason: 'незнакомый раздел');
      expect(AvatarCatalogItem.fromCatalog(_row('ava_top_', {'slot': 'top', 'key': ''})), isNull);
    });
  });
}
