import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/models/avatar_look.dart';

/// Партия 26.12.2026: свои мужские причёски, глаза, «Мягкие» брови и рты — в
/// каталоге сервера. `avatar_live_catalog.json` — его снимок.
void main() {
  final rows = (jsonDecode(File('test/fixtures/avatar_live_catalog.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
  final cat = AvatarCatalog.instance;
  setUp(() => cat.setRemote([for (final r in rows) ?AvatarCatalogItem.fromCatalog(r)]));
  tearDown(() => cat.setRemote(const []));

  final base = AvatarLook.defaultFor('male');

  test('рот из каталога рисуется и переживает запись', () {
    expect([for (final m in cat.items('mouth')) m.key], ['calm', 'happy']);
    final l = AvatarLook.tryParse(base.copyWith(mouth: true, mouthShape: 'happy').encode())!;
    expect(l.mouthShape, 'happy');
    final mouths = [for (final x in avatarLayers(l)) if (x.asset.startsWith('mouth')) x];
    expect(mouths.single.url, contains('/ava_mouth_happy/'));
    // Партнёр на прежней сборке видит обычную улыбку, а не пустое лицо.
    expect(l.toJson()['mouth'], 1);
  });

  test('прежние записи читаются как раньше', () {
    final old = base.toJson()..remove('mk')..remove('bag');
    final l = AvatarLook.fromJson(old);
    expect(l.mouthShape, isNull);
    expect(l.bags, isTrue);
    expect([for (final x in avatarLayers(l)) x.asset], contains('mouth'));
    expect(base.toJson().containsKey('mk') || base.toJson().containsKey('bag'), isFalse, reason: 'лишнего не пишем');
  });

  test('улыбку и «без рта» выбирают поверх нового рта', () {
    final happy = base.copyWith(mouthShape: 'happy');
    expect(happy.copyWith(clearMouthShape: true).mouthShape, isNull);
    expect([for (final x in avatarLayers(happy.copyWith(mouth: false))) if (x.asset.startsWith('mouth')) x], isEmpty);
  });

  test('рот, которого каталог не знает, — обычная улыбка', () {
    expect([for (final x in avatarLayers(base.copyWith(mouthShape: 'zzz'))) x.asset], contains('mouth'));
  });

  test('синяки под глазами снимаются', () {
    final l = AvatarLook.tryParse(base.copyWith(eyeShape: 'warm', bags: false).encode())!;
    expect(l.bags, isFalse);
    expect([for (final x in avatarLayers(l)) x.asset], isNot(contains('eye_warm_bag')));
    expect([for (final x in avatarLayers(l.copyWith(bags: true))) x.asset], contains('eye_warm_bag'));
  });

  test('у любой вещи каталога есть все слои: вшитый файл или адрес', () {
    final missing = <String>{};
    for (final e in cat.items('eye')) {
      for (final b in cat.items('brow')) {
        for (final h in cat.items('male')) {
          final l = base.copyWith(hair: h.key, eyeShape: e.key == 'old' ? null : e.key, clearEyeShape: e.key == 'old', brow: b.key);
          for (final x in avatarLayers(l)) {
            if (x.url == null && !File(x.path).existsSync()) missing.add(x.asset);
          }
        }
      }
    }
    // Тени и блика у ёжика нет и в сборке.
    expect(missing, isEmpty);
  });

  test('у новых вещей названия на девяти языках и все бесплатные', () {
    for (final r in rows.where((r) => (r['data'] as Map)['sort'] != null)) {
      final name = (r['data'] as Map)['name'] as Map;
      expect(name.keys.toSet(), {'ru', 'en', 'pt', 'it', 'es', 'fr', 'de', 'uk', 'zh'}, reason: '${r['id']}');
      expect(r['price'], 0, reason: '${r['id']}');
    }
  });
}
