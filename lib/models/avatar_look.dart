/// Аватар для виджета «Дни вместе» (13.12.2026): человек собирает себя из
/// слоёв художницы вместо готовых парня и девушки (`widget_couple_*`).
///
/// Слои лежат в `assets/avatar/` (общий холст 768, голова в профиль лицом
/// влево); собирает их `togetherly-badges-hand/widget-avatar/export_app.py`.
/// Порядок, цвета и правила окраски повторяют принятый владельцем макет
/// https://claude.ai/artifact/Vz5K1WcVNyspqga8fuCSTa — менять вместе с ним.
///
/// Что платное (раскладка 10.12.2026): «быть собой» бесплатно — кожа, глаза,
/// брови, рот, все чёлки, натуральные цвета, простые вещи, крестик; «нарядиться»
/// за монеты — три затылка, восемь вещей, очки и серьги; свой цвет и яркие
/// цвета — с Togetherly+; поцелуй — только подарок от партнёра.
library;

import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'avatar_catalog.dart';

export 'avatar_catalog.dart';

// ── Наборы ──────────────────────────────────────────────────────────────────

/// Тона кожи художницы.
const List<Color> kAvatarSkins = [
  Color(0xFFFFE9E0), Color(0xFFFFDBCA), Color(0xFFF7C6AE),
  Color(0xFFE0AB90), Color(0xFFBB917A), Color(0xFF98705E),
];

/// Цвета глаз: её пять, потом добавленные. Первые семь натуральные.
const List<Color> kAvatarEyeColors = [
  Color(0xFF623D2F), Color(0xFF92B0C0), Color(0xFF788680), Color(0xFF6F812F),
  Color(0xFF7C693E), Color(0xFF2B2224), Color(0xFFC9963A),
  Color(0xFF8A5AA8), Color(0xFFD98AA6), Color(0xFFB54A4E), Color(0xFF3F8F9E),
];
const int kAvatarEyeFree = 7;

/// Цвета волос: шесть натуральных, потом яркие.
const List<Color> kAvatarHairColors = [
  Color(0xFF2F2624), Color(0xFF4A3128), Color(0xFF7A5440),
  Color(0xFFA07A55), Color(0xFFE2C08A), Color(0xFFC4653A),
  Color(0xFFE79BB0), Color(0xFF8FB4E0),
];
const int kAvatarHairFree = 6;

/// Цвета одежды — все бесплатные.
const List<Color> kAvatarClothColors = [
  Color(0xFFF4EFE8), Color(0xFF6F8FBF), Color(0xFFE9A7AC),
  Color(0xFF8FB08A), Color(0xFFE6C46E), Color(0xFF4B4F5C),
];

/// Зрачок новых глаз — всегда её тёмный, не красится.
const Color kAvatarPupil = Color(0xFF402828);

/// Причёски: две её цельные и чёлка × затылок (36 сочетаний).
const List<String> kAvatarFronts = ['f1', 'f2', 'f3', 'f4', 'f5', 'f6'];
const List<String> kAvatarBacks = ['b1', 'b2', 'b3', 'b4', 'b5', 'b6'];

/// Мужские (13.12.2026): её мужские чёлки Ч7, Ц1, Ц3, Ц4, Ц5 идут только
/// со своим затылком З7 (b7) — с женскими не смешиваются, поэтому это готовые
/// причёски, а не «чёлка × затылок». Все бесплатные.
/// `f8b7` «Ёжик» — короткая, нарисована по её линии (draw_crewcut.py, 13.12.2026).
const List<String> kAvatarMaleHairs = ['w5b7', 'f8b7', 'f7b7', 'w3b7', 'w4b7', 'w1b7'];

final Map<String, String> kAvatarHairs = {
  'lock_bob': 'lock_bob',
  'strand_wavy': 'strand_wavy',
  for (final f in kAvatarFronts)
    for (final b in kAvatarBacks) '$f$b': '$f$b',
  for (final m in kAvatarMaleHairs) m: m,
};

/// Одежда по порядку макета. У рубашки и толстовки шесть слоёв.
const List<String> kAvatarTops = [
  'long', 'sweater', 'stand', 'cuff', 'hood', 'hoodvest', 'three', 'elbow',
  'tee', 'tank', 'wide', 'offsh', 'shirt', 'hoodie',
];
const Set<String> kAvatarFullTops = {'shirt', 'hoodie'};

/// Глаза: null — «Прежние» (картинкой на цвет), n1…n11 — новые.
const List<String?> kAvatarEyeShapes = [
  null, 'n1', 'n2', 'n3', 'n4', 'n5', 'n6', 'n7', 'n8', 'n9', 'n10', 'n11',
];
const List<String?> kAvatarBrows = ['arc', 'straight', 'sharp', 'thin', null];

/// Украшения; точка, вокруг которой крутится и растёт, — доли холста.
const List<String> kAvatarAccs = ['glasses', 'kiss', 'hoop', 'cross', 'studs', 'tongue'];
const Map<String, Offset> kAvatarAccOrigin = {
  'glasses': Offset(0.30, 0.52), 'kiss': Offset(0.40, 0.67), 'hoop': Offset(0.549, 0.743),
  'cross': Offset(0.551, 0.758), 'studs': Offset(0.606, 0.571), 'tongue': Offset(0.13, 0.707),
};

// ── Цены ────────────────────────────────────────────────────────────────────

enum PriceKind { free, coins, plus, gift }

class AvatarPrice {
  final PriceKind kind;
  final int coins;
  const AvatarPrice.free() : kind = PriceKind.free, coins = 0;
  const AvatarPrice.coins(this.coins) : kind = PriceKind.coins;
  const AvatarPrice.plus() : kind = PriceKind.plus, coins = 0;
  const AvatarPrice.gift() : kind = PriceKind.gift, coins = 0;
}

/// Затылки за монеты: одна покупка открывает шесть причёсок (с любой чёлкой).
const Map<String, int> kAvatarBackPrice = {'b1': 40, 'b3': 40, 'b5': 40};
const Map<String, int> kAvatarTopPrice = {
  'stand': 30, 'cuff': 30, 'hoodvest': 30, 'three': 30, 'elbow': 30,
  'wide': 30, 'offsh': 30, 'hoodie': 30,
};
const Map<String, int> kAvatarAccPrice = {'glasses': 20, 'hoop': 20, 'studs': 20, 'tongue': 20};

/// Одна выбранная вещь или цвет — то, что можно купить или открыть.
@immutable
class AvatarItem {
  final String type; // skin, hair, top, acc, hairColor, eyeColor, clothColor
  final String id;
  final Color? color;
  const AvatarItem._(this.type, this.id, [this.color]);
  AvatarItem.skin(int i) : this._('skin', '$i');
  const AvatarItem.hair(String key) : this._('hair', key);
  const AvatarItem.top(String key) : this._('top', key);
  const AvatarItem.acc(String key) : this._('acc', key);
  AvatarItem.hairColor(Color c) : this._('hairColor', '', c);
  AvatarItem.eyeColor(Color c) : this._('eyeColor', '', c);
  AvatarItem.clothColor(Color c) : this._('clothColor', '', c);

  /// Ключ владения в `owned_features` (сервер, `/api/coins/purchase-feature`).
  /// Причёска «чёлка × затылок» платится затылком — ключ по затылку; цельная и
  /// мужская — своим ключом (`ava:hair_<ключ>`, каталог).
  String get featureKey => switch (type) {
        'hair' => AvatarCatalog.instance.hairItem(id)?.featureKey ?? 'ava:back_${AvatarCatalog.instance.backOf(id) ?? ''}',
        'top' => 'ava:top_$id',
        'acc' => 'ava:acc_$id',
        _ => 'ava:$type',
      };

  PriceKind get kind => avatarItemPrice(this).kind;

  @override
  bool operator ==(Object o) => o is AvatarItem && o.type == type && o.id == id && o.color == color;
  @override
  int get hashCode => Object.hash(type, id, color);
}

bool _inFree(List<Color> list, int free, Color c) =>
    list.take(free).any((x) => x.toARGB32() == c.toARGB32());

/// Цена вещи из каталога: подарок, Плюс, монеты или бесплатно.
AvatarPrice _priceOf(AvatarCatalogItem? i) {
  if (i == null) return const AvatarPrice.free();
  if (i.gift) return const AvatarPrice.gift();
  if (i.plus) return const AvatarPrice.plus();
  return i.price > 0 ? AvatarPrice.coins(i.price) : const AvatarPrice.free();
}

/// Цены — из каталога (вшитые вещи с прежними ценами, записи сервера поверх).
AvatarPrice avatarItemPrice(AvatarItem it) {
  final cat = AvatarCatalog.instance;
  switch (it.type) {
    case 'hair':
      final back = cat.backOf(it.id);
      return _priceOf(cat.hairItem(it.id) ?? (back == null ? null : cat.find('back', back)));
    case 'top':
      return _priceOf(cat.find('top', it.id));
    case 'acc':
      return _priceOf(cat.find('acc', it.id));
    case 'hairColor':
      return _inFree(kAvatarHairColors, kAvatarHairFree, it.color!) ? const AvatarPrice.free() : const AvatarPrice.plus();
    case 'eyeColor':
      return _inFree(kAvatarEyeColors, kAvatarEyeFree, it.color!) ? const AvatarPrice.free() : const AvatarPrice.plus();
    case 'clothColor':
      return _inFree(kAvatarClothColors, kAvatarClothColors.length, it.color!) ? const AvatarPrice.free() : const AvatarPrice.plus();
  }
  return const AvatarPrice.free();
}

/// Что в образе ещё не оплачено: купленное (`owned`) и Плюс снимают своё.
List<AvatarItem> unpaidItems(AvatarLook l, {required Set<String> owned, required bool plus}) {
  final items = <AvatarItem>[
    AvatarItem.hair(l.hair),
    if (l.top != null) AvatarItem.top(l.top!),
    for (final a in l.acc) AvatarItem.acc(a),
    AvatarItem.hairColor(l.hairColor),
    AvatarItem.eyeColor(l.eyeColor),
    AvatarItem.clothColor(l.clothColor),
  ];
  final out = <AvatarItem>[];
  for (final it in items) {
    final k = it.kind;
    if (k == PriceKind.free) continue;
    if (k == PriceKind.plus && plus) continue;
    if ((k == PriceKind.coins || k == PriceKind.gift) && owned.contains(it.featureKey)) continue;
    out.add(it);
  }
  return out;
}

// ── Положение украшения ─────────────────────────────────────────────────────

/// Сдвиг в долях холста, поворот в градусах, размер, отражение — пять чисел
/// на вещь, как в макете (`state.pos`).
@immutable
class AccPos {
  final double x, y, r, s;
  final bool f;
  const AccPos({this.x = 0, this.y = 0, this.r = 0, this.s = 1, this.f = false});
  static const zero = AccPos();

  AccPos copyWith({double? x, double? y, double? r, double? s, bool? f}) =>
      AccPos(x: x ?? this.x, y: y ?? this.y, r: r ?? this.r, s: s ?? this.s, f: f ?? this.f);

  Map<String, dynamic> toJson() => {
        if (x != 0) 'x': _r4(x), if (y != 0) 'y': _r4(y), if (r != 0) 'r': _r4(r),
        if (s != 1) 's': _r4(s), if (f) 'f': 1,
      };
  factory AccPos.fromJson(dynamic j) {
    if (j is! Map) return zero;
    double n(dynamic v, double d) => v is num && v.isFinite ? v.toDouble() : d;
    return AccPos(
      x: n(j['x'], 0).clamp(-0.5, 0.5), y: n(j['y'], 0).clamp(-0.5, 0.5),
      r: n(j['r'], 0).clamp(-180, 180), s: n(j['s'], 1).clamp(0.4, 1.8),
      f: j['f'] == 1 || j['f'] == true,
    );
  }
  bool get isZero => x == 0 && y == 0 && r == 0 && s == 1 && !f;

  @override
  bool operator ==(Object o) => o is AccPos && o.x == x && o.y == y && o.r == r && o.s == s && o.f == f;
  @override
  int get hashCode => Object.hash(x, y, r, s, f);
}

double _r4(double v) => (v * 10000).roundToDouble() / 10000;

// ── Образ ───────────────────────────────────────────────────────────────────

@immutable
class AvatarLook {
  final int skin;
  final String hair;
  final Color hairColor;
  final String? eyeShape;
  final Color eyeColor;
  final String? brow;
  final bool mouth;

  /// Рот из каталога; null — вшитая улыбка.
  final String? mouthShape;

  /// Синяки под глазами: у новых глаз это отдельный слой.
  final bool bags;
  final String? top;
  final Color clothColor;
  final List<String> acc;
  final Map<String, AccPos> pos;

  const AvatarLook({
    required this.skin,
    required this.hair,
    required this.hairColor,
    required this.eyeShape,
    required this.eyeColor,
    required this.brow,
    required this.mouth,
    this.mouthShape,
    this.bags = true,
    required this.top,
    required this.clothColor,
    this.acc = const [],
    this.pos = const {},
  });

  /// Образ по умолчанию: всё бесплатное, чтобы первый же вид был законченным.
  /// У парня — её мужская «Прядями» (Ц5 с затылком З7).
  factory AvatarLook.defaultFor(String gender) => gender == 'male'
      ? AvatarLook(
          skin: 2, hair: 'w5b7', hairColor: kAvatarHairColors[1], eyeShape: 'n3',
          eyeColor: kAvatarEyeColors[0], brow: 'straight', mouth: true, top: 'tee',
          clothColor: kAvatarClothColors[5])
      : AvatarLook(
          skin: 1, hair: 'f5b4', hairColor: kAvatarHairColors[2], eyeShape: 'n9',
          eyeColor: kAvatarEyeColors[0], brow: 'arc', mouth: true, top: 'hood',
          clothColor: kAvatarClothColors[1]);

  AvatarLook copyWith({
    int? skin, String? hair, Color? hairColor, String? eyeShape, bool clearEyeShape = false,
    Color? eyeColor, String? brow, bool clearBrow = false, bool? mouth, String? top,
    bool clearTop = false, Color? clothColor, List<String>? acc, Map<String, AccPos>? pos,
    String? mouthShape, bool clearMouthShape = false, bool? bags,
  }) =>
      AvatarLook(
        skin: skin ?? this.skin,
        hair: hair ?? this.hair,
        hairColor: hairColor ?? this.hairColor,
        eyeShape: clearEyeShape ? null : (eyeShape ?? this.eyeShape),
        eyeColor: eyeColor ?? this.eyeColor,
        brow: clearBrow ? null : (brow ?? this.brow),
        mouth: mouth ?? this.mouth,
        mouthShape: clearMouthShape ? null : (mouthShape ?? this.mouthShape),
        bags: bags ?? this.bags,
        top: clearTop ? null : (top ?? this.top),
        clothColor: clothColor ?? this.clothColor,
        acc: acc ?? this.acc,
        pos: pos ?? this.pos,
      );

  AccPos posOf(String key) => pos[key] ?? AccPos.zero;

  Map<String, dynamic> toJson() => {
        'v': 1,
        'skin': skin,
        'hair': hair,
        'hc': _hex(hairColor),
        'eye': eyeShape ?? '',
        'ec': _hex(eyeColor),
        'brow': brow ?? '',
        'mouth': mouth ? 1 : 0,
        // Отдельными полями: прежняя сборка у партнёра рисует обычную улыбку.
        if (mouthShape != null) 'mk': mouthShape,
        if (!bags) 'bag': 0,
        'top': top ?? '',
        'cc': _hex(clothColor),
        'acc': acc,
        if (pos.isNotEmpty)
          'pos': {for (final e in pos.entries) if (acc.contains(e.key) && !e.value.isZero) e.key: e.value.toJson()},
      };

  String encode() => jsonEncode(toJson());

  /// Чтение: испорченное заменяется, а ключ вещи, которую эта сборка или
  /// ещё не загруженный каталог не знает, хранится как есть — иначе новая
  /// вещь из каталога стёрлась бы при первом же сохранении. Заменой такой
  /// вещи занимается [avatarLayers] при рисовании.
  factory AvatarLook.fromJson(Map j) {
    final d = AvatarLook.defaultFor('female');
    int skin = j['skin'] is int ? j['skin'] as int : d.skin;
    if (skin < 0 || skin >= kAvatarSkins.length) skin = d.skin;
    bool ok(dynamic v) => v is String && _itemKey.hasMatch(v);
    final hair = ok(j['hair']) ? j['hair'] as String : d.hair;
    final eye = ok(j['eye']) && j['eye'] != 'old' ? j['eye'] as String : null;
    final brow = j['brow'] == '' ? null : (ok(j['brow']) ? j['brow'] as String : d.brow);
    final top = ok(j['top']) ? j['top'] as String : null;
    final acc = <String>[
      for (final a in (j['acc'] is List ? j['acc'] as List : const []))
        if (ok(a)) a as String,
    ];
    final posRaw = j['pos'] is Map ? j['pos'] as Map : const {};
    return AvatarLook(
      skin: skin,
      hair: hair,
      hairColor: _color(j['hc']) ?? d.hairColor,
      eyeShape: eye,
      eyeColor: _color(j['ec']) ?? d.eyeColor,
      brow: brow,
      mouth: j['mouth'] != 0,
      mouthShape: ok(j['mk']) ? j['mk'] as String : null,
      bags: j['bag'] != 0,
      top: top,
      clothColor: _color(j['cc']) ?? d.clothColor,
      acc: acc,
      pos: {for (final a in acc) if (posRaw[a] != null) a: AccPos.fromJson(posRaw[a])},
    );
  }

  static AvatarLook? tryParse(dynamic raw) {
    try {
      if (raw is Map) return AvatarLook.fromJson(raw);
      if (raw is String && raw.isNotEmpty) {
        final j = jsonDecode(raw);
        if (j is Map) return AvatarLook.fromJson(j);
      }
    } catch (_) {}
    return null;
  }

  @override
  bool operator ==(Object o) => o is AvatarLook && o.encode() == encode();
  @override
  int get hashCode => encode().hashCode;
}

/// Ключ вещи: так пишет и каталог (`AvatarCatalogItem.fromCatalog`).
final RegExp _itemKey = RegExp(r'^[a-z0-9_]{1,24}$');

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
Color? _color(dynamic v) {
  if (v is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v)) return null;
  return Color(0xFF000000 | int.parse(v.substring(1), radix: 16));
}

// ── Слои ────────────────────────────────────────────────────────────────────

/// Один слой: картинка из `assets/avatar/<asset>.webp` или, если вещь из
/// каталога, по адресу [url]. С [tint] — маска, закрашенная цветом (белая с
/// прозрачностью), без — готовая картинка.
@immutable
class AvatarLayer {
  final String asset;
  final Color? tint;
  final double opacity;
  final String? acc;

  /// Адрес файла записи каталога; null — вшитая картинка [path].
  final String? url;
  const AvatarLayer(this.asset, {this.tint, this.opacity = 1, this.acc, this.url});
  String get path => 'assets/avatar/$asset.webp';

  /// Слой нарисован на холсте с запасом [kAvatarHairPad] со всех сторон:
  /// так у причёсок, чёлки и хвосты которых выходят за холст художницы.
  bool get padded => asset.startsWith('hair_');

  /// Куда класть слой, если холст художницы — [canvas].
  Rect rectIn(Rect canvas) => padded ? canvas.inflate(canvas.width * kAvatarHairPad) : canvas;

  /// Сторона картинки, под которую декодировать слой: у причёски холст шире.
  int decodeSide(int canvasSide) =>
      padded ? (canvasSide * (1 + 2 * kAvatarHairPad)).ceil().clamp(64, 1024) : canvasSide;
}

/// Запас холста причёсок со всех сторон, доля стороны холста художницы
/// (512 из 3072). Без него чёлку и хвост срезало краем холста.
const double kAvatarHairPad = 512 / 3072;

/// Оттенок того же цвета: тень темнее, блик светлее.
Color avatarMix(Color c, double k, [double add = 0]) {
  int ch(double v) => (v * 255 * k + add).round().clamp(0, 255);
  return Color.fromARGB(255, ch(c.r), ch(c.g), ch(c.b));
}

/// Мешочек под глазом — тоном кожи: на светлой её ×0,72, к тёмной мягче.
Color avatarBagColor(Color skin) {
  final r = skin.r * 255, g = skin.g * 255, b = skin.b * 255;
  final k = 0.72 + (((238 - (r + g + b) / 3) / 118).clamp(0.0, 1.0)) * 0.12;
  return Color.fromARGB(255, (r * k).round(), (g * k * 0.97).round(), (b * k).round());
}

/// «Прежним» глазам, нарисованным картинкой на цвет, берётся ближайший из её пяти.
int nearestOldEye(Color c) {
  var best = 0;
  var bd = double.infinity;
  for (var i = 0; i < 5; i++) {
    final e = kAvatarEyeColors[i];
    final d = (c.r - e.r) * (c.r - e.r) + (c.g - e.g) * (c.g - e.g) + (c.b - e.b) * (c.b - e.b);
    if (d < bd) {
      bd = d;
      best = i;
    }
  }
  return best;
}

/// Порядок слоёв как в макете: кожа → одежда → глаза → румянец и рот → брови →
/// украшения под волосами → волосы (заливка, тень, блик, линии) → украшения
/// поверх волос (очки).
///
/// Вещи и их слои — из каталога ([AvatarCatalog]): у вещи из записи слой
/// несёт адрес файла, у вшитой — путь в сборке. Вещь, которой нет ни там, ни
/// там (каталог ещё не загрузился, запись убрали), заменяется: причёска —
/// причёской по умолчанию, остальное просто не рисуется.
List<AvatarLayer> avatarLayers(AvatarLook l) {
  final cat = AvatarCatalog.instance;
  final out = <AvatarLayer>[AvatarLayer('skin_${l.skin}')];
  final topItem = l.top == null ? null : cat.find('top', l.top!);
  if (topItem != null) {
    final top = topItem.key, c = l.clothColor;
    AvatarLayer part(String name, {Color? tint}) => AvatarLayer('top_${top}_$name', tint: tint, url: topItem.layers[name]);
    // Шесть слоёв (рубашка, толстовка) или три: у записи — по её слоям.
    final full = topItem.layers.isEmpty ? kAvatarFullTops.contains(top) : topItem.layers.containsKey('deep');
    if (full) {
      out
        ..add(part('fill', tint: c))
        ..add(part('shade', tint: avatarMix(c, 0.82)))
        ..add(part('deep', tint: avatarMix(c, 0.62)))
        ..add(part('light', tint: avatarMix(c, 1.15, 18)))
        ..add(part('buttons'))
        ..add(part('lines'));
    } else {
      out
        ..add(part('fill', tint: c))
        ..add(part('shade', tint: avatarMix(c, 0.84)))
        ..add(part('lines'));
    }
  }
  final eyeItem = l.eyeShape == null ? null : cat.find('eye', l.eyeShape!);
  final shape = eyeItem?.key;
  if (eyeItem == null) {
    out.add(AvatarLayer('eye_${nearestOldEye(l.eyeColor)}'));
  } else {
    AvatarLayer part(String name, {Color? tint}) => AvatarLayer('eye_${shape}_$name', tint: tint, url: eyeItem.layers[name]);
    if (l.bags) out.add(part('bag', tint: avatarBagColor(kAvatarSkins[l.skin])));
    out
      ..add(part('white'))
      ..add(part('front', tint: l.eyeColor))
      ..add(part('iris', tint: kAvatarPupil))
      ..add(part('lines'));
  }
  out.add(const AvatarLayer('blush'));
  if (l.mouth) {
    final m = l.mouthShape == null ? null : cat.find('mouth', l.mouthShape!);
    out.add(m == null ? const AvatarLayer('mouth') : AvatarLayer('mouth_${m.key}', url: m.layers['img']));
  }
  final browItem = l.brow == null ? null : cat.find('brow', l.brow!);
  if (shape != null && browItem != null) {
    // У брови слой на каждую форму глаз — ключом формы.
    out.add(AvatarLayer('brow_${browItem.key}_$shape', tint: avatarMix(l.hairColor, 0.8), url: browItem.layers[shape]));
  }
  final accs = [for (final a in l.acc) ?cat.find('acc', a)]..sort((a, b) => a.z.compareTo(b.z));
  AvatarLayer accLayer(AvatarCatalogItem a) => AvatarLayer('acc_${a.key}', acc: a.key, url: a.layers['img']);
  for (final a in accs) {
    if (!a.overHair) out.add(accLayer(a));
  }
  final h = cat.knowsHair(l.hair) ? l.hair : AvatarLook.defaultFor('female').hair, c = l.hairColor;
  AvatarLayer hair(String name, {Color? tint, double opacity = 1}) =>
      AvatarLayer('hair_${h}_$name', tint: tint, opacity: opacity, url: cat.hairLayerUrl(h, name));
  out
    ..add(hair('fill', tint: c))
    ..add(hair('shade', tint: avatarMix(c, 0.86)))
    ..add(hair('shine', tint: avatarMix(c, 1.3, 30), opacity: 0.6))
    ..add(hair('lines'));
  for (final a in accs) {
    if (a.overHair) out.add(accLayer(a));
  }
  return out;
}

/// Точка, вокруг которой украшение крутится и растёт (доли холста).
Offset avatarAccOrigin(String key) => AvatarCatalog.instance.find('acc', key)?.origin ?? kAvatarAccOrigin[key] ?? const Offset(0.5, 0.5);

/// Сколько причёски выходят за холст художницы, в долях его стороны
/// (замер слоёв 13.12.2026, `mock_pad/`: чёлка Ч1 с пучком — вперёд на
/// 420 из 3072, Ч4 с пучком — вверх на 228, затылок — назад на 68).
/// По нему редактор оставляет над макушкой место для пучка и кока.
/// Пересобрал причёски — перемерь. Раскладка виджета — `days_rooms.dart`.
const Rect kAvatarHairBounds = Rect.fromLTRB(-420 / 3072, -228 / 3072, 3140 / 3072, 1);
