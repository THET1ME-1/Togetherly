import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'avatar_look.dart';

/// Каталог вещей аватара виджета «Дни вместе» (13.12.2026, владелец: «почему
/// зашит? сделай по-человечески»).
///
/// Вещи — записи каталога вида `ava_item` (id `ava_<раздел>_<ключ>`): раздел,
/// ключ, названия на девяти языках, цена, порядок, «скрыть», слои картинок
/// (файлы той же записи). Новая вещь появляется у людей записью, без сборки.
///
/// Вшитые в сборку вещи (`assets/avatar/`) — основа и запас: без сети и до
/// первой загрузки каталога всё рисуется по ним. Запись с тем же разделом и
/// ключом правит вшитую: цену, название, порядок, слои или прячет её.
/// Заливает записи `pocketbase/upload_ava_items.py`.

/// Разделы: чёлка, затылок, цельная, мужская, одежда, украшение, глаза, брови,
/// рот (26.12.2026; сборки до него раздел пропускают).
const Set<String> kAvatarSlots = {'front', 'back', 'whole', 'male', 'top', 'acc', 'eye', 'brow', 'mouth'};

@immutable
class AvatarCatalogItem {
  final String slot;
  final String key;

  /// Названия по языкам; пусто — берётся строка словаря приложения.
  final Map<String, String> name;

  /// Цена в монетах (0 — бесплатно), открыто с Плюсом, только подарком.
  final int price;
  final bool plus;
  final bool gift;

  /// Место в разделе — меньше левее.
  final int sort;

  /// Убрана из выбора; у тех, кто её уже носит, рисуется.
  final bool hidden;

  /// Слои из каталога: имя → адрес файла. Пусто — вшитые картинки.
  final Map<String, String> layers;

  /// У украшения: точка, вокруг которой оно крутится и растёт (доли холста),
  /// и лежит ли поверх волос (очки) или под ними (серьги).
  final Offset? origin;
  final bool overHair;

  /// Порядок рисования украшений (серьги и крестик лежат друг на друге);
  /// не задан — порядок в выборе.
  final int? zOrder;
  int get z => zOrder ?? sort;

  const AvatarCatalogItem({
    required this.slot,
    required this.key,
    this.name = const {},
    this.price = 0,
    this.plus = false,
    this.gift = false,
    this.sort = 500,
    this.hidden = false,
    this.layers = const {},
    this.origin,
    this.overHair = false,
    this.zOrder,
  });

  /// Запись каталога → вещь; null — запись не про аватар или испорчена.
  static AvatarCatalogItem? fromCatalog(Map<String, dynamic> row) {
    final data = row['data'];
    if (data is! Map) return null;
    final slot = data['slot'];
    final key = data['key'];
    if (slot is! String || !kAvatarSlots.contains(slot)) return null;
    if (key is! String || !RegExp(r'^[a-z0-9_]{1,24}$').hasMatch(key)) return null;
    Map<String, String> strings(dynamic v) => v is Map
        ? {
            for (final e in v.entries)
              if (e.key is String && e.value is String && (e.value as String).isNotEmpty) e.key as String: e.value as String,
          }
        : const {};
    final o = data['origin'];
    return AvatarCatalogItem(
      slot: slot,
      key: key,
      name: strings(data['name']),
      price: row['price'] is num ? (row['price'] as num).toInt().clamp(0, 100000) : 0,
      plus: data['plus'] == true,
      gift: data['gift'] == true,
      sort: data['sort'] is num ? (data['sort'] as num).toInt() : (row['sort'] is num ? (row['sort'] as num).toInt() : 500),
      hidden: data['hidden'] == true,
      layers: strings(data['layers']),
      origin: o is List && o.length == 2 && o[0] is num && o[1] is num ? Offset((o[0] as num).toDouble(), (o[1] as num).toDouble()) : null,
      overHair: data['over_hair'] == true,
      zOrder: data['z'] is num ? (data['z'] as num).toInt() : null,
    );
  }

  /// Ключ владения в `owned_features`: по нему продаёт сервер и по нему же
  /// покупали выпущенные сборки (`ava:back_b1`, `ava:top_hoodie`). Цельная и
  /// мужская причёска — `ava:hair_<ключ>`. Id записи — `ava_` + то же.
  String get featureKey => switch (slot) {
        'front' => '',
        'whole' || 'male' => 'ava:hair_$key',
        _ => 'ava:${slot}_$key',
      };

  /// Название на языке; нет его — английское, нет и его — null (тогда
  /// словарь приложения).
  String? nameFor(String lang) => name[lang] ?? name['en'] ?? name['ru'];

  /// Запись правит вшитую вещь: что в записи есть — то и берётся.
  AvatarCatalogItem overriddenBy(AvatarCatalogItem r, {required bool keepSort}) => AvatarCatalogItem(
        slot: slot,
        key: key,
        name: r.name.isEmpty ? name : r.name,
        price: r.price,
        plus: r.plus,
        gift: r.gift || gift,
        sort: keepSort ? sort : r.sort,
        hidden: r.hidden,
        layers: {...layers, ...r.layers},
        origin: r.origin ?? origin,
        overHair: r.overHair || overHair,
        zOrder: r.zOrder ?? zOrder,
      );
}

/// Прежний порядок рисования украшений под волосами.
const List<String> _accDrawOrder = ['kiss', 'tongue', 'studs', 'hoop', 'cross'];

/// Вшитые вещи — то, что было в сборке до каталога, с прежними ценами и
/// порядком (шаг 10, чтобы запись могла встать между).
List<AvatarCatalogItem> avatarBuiltinItems() {
  final out = <AvatarCatalogItem>[];
  void put(String slot, List<String> keys, {int Function(String k)? price, bool Function(String k)? gift}) {
    for (var i = 0; i < keys.length; i++) {
      final k = keys[i];
      out.add(AvatarCatalogItem(
        slot: slot,
        key: k,
        price: price?.call(k) ?? 0,
        gift: gift?.call(k) ?? false,
        sort: i * 10,
        origin: slot == 'acc' ? kAvatarAccOrigin[k] : null,
        overHair: slot == 'acc' && k == 'glasses',
        zOrder: slot == 'acc' && _accDrawOrder.contains(k) ? _accDrawOrder.indexOf(k) : null,
      ));
    }
  }

  put('front', kAvatarFronts);
  put('back', kAvatarBacks, price: (k) => kAvatarBackPrice[k] ?? 0);
  put('whole', const ['lock_bob', 'strand_wavy']);
  put('male', kAvatarMaleHairs);
  put('top', kAvatarTops, price: (k) => kAvatarTopPrice[k] ?? 0);
  put('acc', kAvatarAccs, price: (k) => kAvatarAccPrice[k] ?? 0, gift: (k) => k == 'kiss');
  put('eye', [for (final e in kAvatarEyeShapes) e ?? 'old']);
  put('brow', [for (final b in kAvatarBrows) ?b]);
  return out;
}

class AvatarCatalog extends ChangeNotifier {
  AvatarCatalog._(this._builtin) {
    _rebuild();
  }

  static final AvatarCatalog instance = AvatarCatalog._(avatarBuiltinItems());

  @visibleForTesting
  factory AvatarCatalog.forTest() => AvatarCatalog._(avatarBuiltinItems());

  final List<AvatarCatalogItem> _builtin;
  List<AvatarCatalogItem> _remote = const [];
  Map<String, AvatarCatalogItem> _all = const {};

  static String _id(String slot, String key) => '$slot/$key';

  /// Вещи из каталога сервера (вид `ava_item`). Зовёт `CatalogService`.
  void setRemote(List<AvatarCatalogItem> items) {
    _remote = List.unmodifiable(items);
    _rebuild();
    notifyListeners();
  }

  void _rebuild() {
    final all = <String, AvatarCatalogItem>{for (final b in _builtin) _id(b.slot, b.key): b};
    for (final r in _remote) {
      final id = _id(r.slot, r.key);
      final b = all[id];
      // Порядок вшитой остаётся, если запись его не задала (500 — «не задан»).
      all[id] = b == null ? r : b.overriddenBy(r, keepSort: r.sort == 500);
    }
    _all = all;
  }

  /// Вещи раздела для выбора: без скрытых, по порядку.
  List<AvatarCatalogItem> items(String slot) {
    final list = [for (final i in _all.values) if (i.slot == slot && !i.hidden) i];
    list.sort((a, b) => a.sort != b.sort ? a.sort.compareTo(b.sort) : a.key.compareTo(b.key));
    return list;
  }

  /// Вещь по разделу и ключу, скрытая тоже (её носят — рисуем).
  AvatarCatalogItem? find(String slot, String key) => _all[_id(slot, key)];

  /// Адрес слоя из каталога или null — вшитая картинка.
  String? layerUrl(String slot, String key, String part) => find(slot, key)?.layers[part];

  static final RegExp _combo = RegExp(r'^(f\d+)(b\d+)$');

  /// Цельная или мужская причёска по ключу.
  AvatarCatalogItem? hairItem(String key) => find('male', key) ?? find('whole', key);

  /// Знакома ли причёска: цельная, мужская или чёлка × затылок, обе известны.
  bool knowsHair(String key) {
    if (hairItem(key) != null) return true;
    final m = _combo.firstMatch(key);
    return m != null && find('front', m[1]!) != null && find('back', m[2]!) != null;
  }

  /// Слой причёски из каталога: у цельной — её слой; у чёлки × затылка — в
  /// затылке `<чёлка>_<слой>`, потом в чёлке `<затылок>_<слой>`. Null —
  /// вшитый файл `hair_<ключ>_<слой>`.
  String? hairLayerUrl(String key, String part) {
    final whole = hairItem(key);
    if (whole != null) return whole.layers[part];
    final m = _combo.firstMatch(key);
    if (m == null) return null;
    return find('back', m[2]!)?.layers['${m[1]}_$part'] ?? find('front', m[1]!)?.layers['${m[2]}_$part'];
  }

  /// Затылок сочетания чёлка × затылок — за него и платят.
  String? backOf(String hair) {
    if (hairItem(hair) != null) return null;
    return _combo.firstMatch(hair)?[2];
  }
}
