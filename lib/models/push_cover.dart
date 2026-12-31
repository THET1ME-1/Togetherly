// Обложка уведомления «А» (28.11.2026) — для своих уведомлений приложения.
//
// Сообщение партнёра доходит и сокетом, пока приложение живо в фоне: тогда
// уведомление ставит само приложение (`PbPushService`), а не пуш сервера.
// Выглядеть оно обязано так же, поэтому здесь тот же сборщик, что у сервера
// (`pocketbase/hotpath/push_cover.py`), строка в строку. Сверка —
// `test/models/push_cover_test.dart` по примерам сервера
// (`test/fixtures/push_cover_cases.json`).
//
// Рисует обложку Android (`notif/NotifCover.kt`, канал `love_app/notif`).

import 'dart:ui' show Color;

import '../l10n/push_cover_texts.dart';

/// Откуда брать картинки: каталог приложения или примеры в тесте.
abstract class CoverLook {
  /// Неподвижный кадр записи каталога (`art_act_miss`, `gift_bouquet`,
  /// `frame_hearts`) или null.
  String? still(String catalogId);

  /// Котик «Моти» для настроения [moodId] или null.
  String? moti(String moodId);

  /// Радиус фото под рамкой [key] в единицах 0..100 (`AvatarFrame.hole`).
  double frameHole(String key);
}

const String _files = 'https://togetherly.day/api/files';

/// Куда ведёт нажатие: своё пространство ссылок уведомлений. Ссылки виджетов
/// сами делают дело (`loveapp://miss` шлёт «Скучаю»), уведомление только
/// открывает экран.
const String kCoverOpen = 'loveapp://open/';

/// Кнопки, которые телефон выполняет сам, не открывая приложение.
const Set<String> kCoverNativeActions = {'reply', 'hug', 'read', 'throw', 'cancel_reset', 'thank'};

/// Встроенные раскраски, чьи превью лежат на сайте
/// (`pocketbase/pb_public/coloring/<id>_thumb.jpg`). Как `РАСКРАСКИ` сервера.
const Set<String> kColoringOnSite = {
  'cafe', 'castle', 'rain', 'ferris', 'metro', 'camping', 'festival', 'baking', 'beach', 'gaming', 'snowman',
  'gingerbread', 'xmas_cookies',
};

/// Хрустальный шар гадания. Как `ШАР_ГАДАНИЯ` сервера.
const String kFortuneBall = 'https://togetherly.day/fortune/push.png';
const String kFortuneMoon = 'https://togetherly.day/fortune/push_moon.png';
const String kFortuneRune = 'https://togetherly.day/fortune/push_rune.png';

/// Подарки, которые принимают ответом текстом (`Gift.wantsReply`): им
/// «Поблагодарить» из шторки не годится. Как `ПОДАРКИ_С_ОТВЕТОМ` сервера.
const Set<String> kGiftsWantReply = {'star'};

/// Код языка как у сервера: первые две буквы, незнакомый — русский.
String coverLanguage(String? code) {
  final c = (code ?? '').trim().toLowerCase();
  final two = c.length >= 2 ? c.substring(0, 2) : c;
  return kPushCoverLanguages.contains(two) ? two : 'ru';
}

String _t(String key, String lang) {
  final variants = kPushCoverTexts[key]!;
  return variants[coverLanguage(lang)] ?? variants['ru']!;
}

String _s(Map<String, Object?> ctx, String key) => (ctx[key] ?? '').toString().trim();

/// Цвета темы человека, как `_тон_темы` сервера: четыре `#RRGGBB` с ролями
/// тона, иначе null.
Map<String, String>? _themeTone(Object? raw) {
  if (raw is! Map) return null;
  final hex = RegExp(r'^#[0-9A-Fa-f]{6}$');
  final out = <String, String>{};
  for (final key in const ['tint', 'label', 'deep', 'label_night']) {
    final v = '${raw[key] ?? ''}';
    if (!hex.hasMatch(v)) return null;
    out[key] = v.toUpperCase();
  }
  return out;
}

/// Цвета темы для обложки («Дни вместе» в цвете темы человека): из светлой
/// схемы плашка, подпись и насыщенный, из тёмной — подпись на тёмной шторке.
Map<String, String> themeAccent({required Color tint, required Color label, required Color deep,
    required Color labelNight}) {
  String hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
  return {'tint': hex(tint), 'label': hex(label), 'deep': hex(deep), 'label_night': hex(labelNight)};
}

/// Только цифры, не больше 40 — волна голосового, как `peaks` сервера.
String _digits(String raw) {
  final only = raw.replaceAll(RegExp(r'[^0-9]'), '');
  return only.length > 40 ? only.substring(0, 40) : only;
}

/// `pb://media/<запись>/<файл>` → ссылка; [size] — миниатюра. У `media.file`
/// объявлена одна, 400x400: другой размер PocketBase отдал бы оригиналом.
String _fromMedia(Object? pb, [String? size]) {
  final s = (pb ?? '').toString().trim();
  if (!s.startsWith('pb://')) return s.startsWith('https://') ? s : '';
  return '$_files/${s.substring('pb://'.length)}${size == null ? '' : '?thumb=$size'}';
}

Map<String, Object?> _picture(String? url) =>
    (url != null && url.isNotEmpty) ? {'url': url} : {'app': true};

List<Map<String, Object?>> _buttons(String lang, List<List<String>> items) => [
      for (final item in items)
        {
          'id': item[0],
          'label': _t(item[1], lang),
          if (item.length > 2) 'link': '$kCoverOpen${item[2]}',
        },
    ];

/// Что показать в обложке нового воспоминания. Секретное, «18+» и
/// запечатанная капсула уходят без фото и названия: экран блокировки видят
/// и чужие. Как `memory_ctx` сервера.
Map<String, Object?> memoryCoverContext(Map<String, dynamic>? data, String name, {String id = ''}) {
  final d = data ?? const {};
  bool on(String k) {
    final v = d[k];
    return v == true || (v is String && v.isNotEmpty) || (v is num && v != 0);
  }

  String text(String k) => d[k] == null ? '' : '${d[k]}';
  if (on('isSecret') || on('isAdult') || on('sealed')) return {'from_name': name, 'memory_id': id};
  final images = d['imageUrls'];
  final photo = text('imageUrl').isNotEmpty
      ? text('imageUrl')
      : (images is List && images.isNotEmpty && images.first != null ? '${images.first}' : '');
  // Без фото — обложка трека, книги или постер фильма; у места — значок.
  final cover = [text('musicCoverUrl'), text('bookCoverUrl'), text('moviePosterUrl')]
      .firstWhere((v) => v.isNotEmpty, orElse: () => '');
  final place = d['latitude'] != null || text('locationName').trim().isNotEmpty;
  return {
    'from_name': name,
    'title': text('title').trim(),
    'photo': photo,
    'cover': cover,
    'place': place ? '1' : '',
    'memory_id': id,
  };
}

/// Картинка воспоминания, как `_обложка_записи` сервера: фото (закрытое),
/// обложка трека, книги или постер, значок места, иначе иконка приложения.
Map<String, Object?> _memoryArt(Map<String, Object?> ctx) {
  final photo = _fromMedia(ctx['photo'], '400x400');
  // Пропуск только нашим файлам: кадр ролика лежит на чужом сайте.
  if (photo.isNotEmpty) return photo.startsWith('$_files/') ? {'url': photo, 'auth': true} : {'url': photo};
  final cover = _s(ctx, 'cover');
  if (cover.startsWith('pb://')) return {'url': _fromMedia(cover, '400x400'), 'auth': true};
  if (cover.startsWith('https://')) return {'url': cover};
  if (_s(ctx, 'place').isNotEmpty) return {'symbol': 'location_on'};
  return {'app': true};
}

/// Лента на этом воспоминании; [reply] — сразу с полем комментария.
String _memoryScreen(Map<String, Object?> ctx, {bool reply = false}) {
  final id = _s(ctx, 'memory_id');
  if (id.isEmpty) return 'memories';
  return 'memories?memory=$id${reply ? '&reply=1' : ''}';
}

/// Комната просмотра пары и ролик, который в ней включить. [screen] — куда
/// попадут сборки, которые метки `watch=1` не знают.
String _roomScreen(Map<String, Object?> ctx, String screen) {
  final args = [
    'watch=1',
    for (final (key, value) in [('group', _s(ctx, 'group_id')), ('src', _s(ctx, 'src'))])
      if (value.isNotEmpty) '$key=${Uri.encodeComponent(value)}',
  ];
  return '$screen?${args.join('&')}';
}

/// События партнёра: у них в обложке отправитель (`person`) — iPhone ставит
/// его аватар в рамке слева. Как `ОТ_ПАРТНЁРА` сервера.
const Set<String> kCoverFromPartner = {
  'miss', 'mood', 'chat', 'memory', 'date', 'snowball', 'gift', 'comment', 'draw', 'reels',
  'live_ask', 'place_arrive', 'fortune', 'watch',
};

/// Обложка вида [kind] на языке [lang] или null, если вид обложки не знает
/// (уведомление показывается по-старому). Повторяет `cover()` сервера.
Map<String, Object?>? buildPushCover(
    String kind, String lang, Map<String, Object?> ctx, CoverLook look) {
  final out = _buildCover(kind, lang, ctx, look);
  final uid = (ctx['from_uid'] ?? '').toString();
  if (out != null && kCoverFromPartner.contains(kind) && uid.isNotEmpty) {
    final frame = _s(ctx, 'frame');
    final fromName = _s(ctx, 'from_name');
    out['person'] = {
      'uid': uid,
      'name': fromName.isNotEmpty ? fromName : _t('partner', lang),
      'avatar': _fromMedia(ctx['avatar']),
      'frame': frame.isEmpty ? '' : (look.still('frame_$frame') ?? ''),
      'frame_hole': _whole(frame.isEmpty ? 31 : look.frameHole(frame)),
    };
  }
  return out;
}

Map<String, Object?>? _buildCover(
    String kind, String lang, Map<String, Object?> ctx, CoverLook look) {
  final fromName = _s(ctx, 'from_name');
  final name = fromName.isNotEmpty ? fromName : _t('partner', lang);
  final body = _s(ctx, 'body');
  final title = _s(ctx, 'title');
  String or(String a, String b) => a.isNotEmpty ? a : b;

  final base = <String, Object?>{'v': 1, 'kind': kind, 'failed': _t('c_failed', lang)};
  final group = (ctx['group_id'] ?? '').toString();
  if (group.isNotEmpty) base['group'] = group;

  switch (kind) {
    case 'miss':
      return {
        ...base,
        'kicker': '${_t('c_miss', lang)} · $name',
        'title': or(title, _t('miss_title', lang)),
        'body': body,
        'tone': 'miss',
        'art': _picture(look.still('art_act_miss')),
        'actions': _buttons(lang, [
          ['hug', 'a_hug_back'],
          ['write', 'a_write', 'chat'],
        ]),
        'link': '${kCoverOpen}miss',
        'event_id': (ctx['event_id'] ?? '').toString(),
      };
    case 'mood':
      final moodId = _s(ctx, 'mood_id');
      return {
        ...base,
        'kicker': '${_t('c_mood', lang)} · $name',
        'title': or(_s(ctx, 'label'), _t('mood_title', lang)),
        'body': or(body, _t('c_mood_today', lang)),
        'tone': 'mood',
        'art': _picture(moodId.isEmpty ? null : look.moti(moodId)),
        'actions': _buttons(lang, [
          ['mood_back', 'a_mood_back', 'mood'],
        ]),
        'link': '${kCoverOpen}mood',
      };
    case 'chat':
      final frame = _s(ctx, 'frame');
      // Аватар оригиналом: он маленький, а миниатюра 400x400 тяжелее.
      final avatar = _fromMedia(ctx['avatar']);
      final ts = ctx['ts'];
      return {
        ...base,
        'kicker': _t('message', lang),
        'title': name,
        'body': body,
        'tone': 'chat',
        'art': _picture(avatar),
        'actions': _buttons(lang, [
          ['reply', 'a_reply'],
          ['hug', 'a_hug'],
          ['read', 'a_read'],
        ]),
        'link': '${kCoverOpen}chat',
        'chat': {
          'from_uid': (ctx['from_uid'] ?? '').toString(),
          'from_name': name,
          'group_id': group,
          'message_id': (ctx['message_id'] ?? '').toString(),
          'ts': ts is num ? ts.toInt() : int.tryParse('${ts ?? ''}') ?? 0,
          'avatar': avatar,
          'frame': frame.isEmpty ? '' : (look.still('frame_$frame') ?? ''),
          'frame_hole': _whole(frame.isEmpty ? 31 : look.frameHole(frame)),
          'you': _t('c_you', lang),
          'queued': _t('c_queued', lang),
          'hugged': _t('c_hugged', lang),
          'image': _fromMedia(ctx['photo'], '400x400'),
          // Голосовое — волна из 40 цифр (`VoicePeaks`), рисуется картинкой.
          'peaks': _digits(_s(ctx, 'peaks')),
          'quick': [_t('q_hug', lang), _t('q_miss', lang), _t('q_love', lang)],
        },
      };
    case 'memory':
      return {
        ...base,
        'kicker': '${_t('c_memory', lang)} · $name',
        'title': or(title, _t('c_memory_new', lang)),
        'body': body,
        'tone': 'memory',
        'art': _memoryArt(ctx),
        'actions': _buttons(lang, [
          ['open', 'a_watch', _memoryScreen(ctx)],
          ['comment', 'a_reply', _memoryScreen(ctx, reply: true)],
        ]),
        'link': '$kCoverOpen${_memoryScreen(ctx)}',
      };
    case 'date':
      final symbol = _s(ctx, 'symbol');
      return {
        ...base,
        'kicker': '${_t('c_date_new', lang)} · $name',
        'title': or(title, _t('date_untitled', lang)),
        'body': body,
        'tone': 'date',
        'art': symbol.isNotEmpty ? {'symbol': symbol} : {'app': true},
        'actions': _buttons(lang, [
          ['open', 'a_open', 'dates'],
        ]),
        'link': '${kCoverOpen}dates',
      };
    case 'snowball':
      return {
        ...base,
        'kicker': '${_t('c_snow', lang)} · $name',
        'title': or(title, _t('snow_title', lang)),
        'body': or(body, _t('snow_body', lang)),
        'tone': 'snow',
        'art': _picture(look.still('art_act_wake')),
        'actions': _buttons(lang, [
          ['throw', 'a_throw'],
        ]),
        'link': '${kCoverOpen}home',
      };
    // Совместная карта: партнёр просит показать, где ты.
    case 'live_ask':
      return {
        ...base,
        'kicker': '${_t('c_map', lang)} · $name',
        'title': or(title, _t('live_ask_title', lang)),
        'body': or(body, _t('live_ask_body', lang)),
        'tone': 'date',
        'art': {'symbol': 'near_me'},
        'actions': _buttons(lang, [
          ['open', 'a_show_place', 'map'],
        ]),
        'link': '${kCoverOpen}map',
      };
    // Гадание: партнёр вытянул карту и ждёт вторую. `duo` — совместимость:
    // ждут не карту, а ответы.
    // `moon` — «Одна Луна на двоих»: 1 — зовёт партнёр, 2 — взошла для обоих.
    case 'fortune' when ctx['moon'] != null && ctx['moon'] != 0:
      return {
        ...base,
        'kicker': '${_t('c_moon', lang)} · $name',
        'title': or(title, _t(ctx['moon'] == 1 ? 'moon_call_title' : 'moon_title', lang).replaceAll('{name}', name)),
        'body': or(body, _t('moon_call_body', lang)),
        'tone': 'date',
        'art': _picture(kFortuneMoon),
        'actions': _buttons(lang, [
          ['open', 'a_moon', 'fortune'],
        ]),
        'link': '${kCoverOpen}fortune',
      };
    // `rune` — мешочек рун: партнёр прислал камень.
    case 'fortune' when ctx['rune'] != null && ctx['rune'] != 0:
      return {
        ...base,
        'kicker': '${_t('c_rune', lang)} · $name',
        'title': or(title, _t('rune_title', lang).replaceAll('{name}', name)),
        'body': or(body, _t('rune_body', lang)),
        'tone': 'date',
        'art': _picture(kFortuneRune),
        'actions': _buttons(lang, [
          ['open', 'a_rune', 'fortune'],
        ]),
        'link': '${kCoverOpen}fortune',
      };
    case 'fortune':
      final duo = ctx['duo'] == 1 || ctx['duo'] == true;
      return {
        ...base,
        'kicker': '${_t(duo ? 'c_duo' : 'c_fortune', lang)} · $name',
        'title': or(title, _t(duo ? 'duo_title' : 'fortune_title', lang).replaceAll('{name}', name)),
        'body': or(body, _t(duo ? 'duo_body' : 'fortune_body', lang)),
        'tone': 'date',
        'art': _picture(kFortuneBall),
        'actions': _buttons(lang, [
          ['open', duo ? 'a_duo' : 'a_draw_card', 'fortune'],
        ]),
        'link': '${kCoverOpen}fortune',
      };
    // Наши точки (TOG-7): «Аня пришла: Дом», картинка — значок точки.
    case 'place_arrive':
      final symbol = _s(ctx, 'symbol');
      return {
        ...base,
        'kicker': '${_t('c_map', lang)} · $name',
        'title': or(title, name),
        'body': or(body, _t('point_body', lang)),
        'tone': 'date',
        'art': {'symbol': symbol.isEmpty ? 'location_on' : symbol},
        'actions': _buttons(lang, [
          ['open', 'a_open', 'map'],
        ]),
        'link': '${kCoverOpen}map',
      };
    case 'gift':
      final key = _s(ctx, 'gift_key');
      // Подарком бывает и рамка (`frame_<ключ>` — своя запись каталога).
      final record = key.startsWith('frame_') ? key : (key.isNotEmpty ? 'gift_$key' : '');
      final giftId = _s(ctx, 'gift_id');
      // «Поблагодарить» из шторки — тот же отклик, что принятие в приложении.
      // Звезде нужно желание текстом, рамку не принимают.
      final thank = giftId.isNotEmpty &&
          key.isNotEmpty &&
          !key.startsWith('frame_') &&
          !kGiftsWantReply.contains(key);
      return {
        ...base,
        'kicker': '${_t('c_gift', lang)} · $name',
        'title': or(title, _t('c_gift', lang)),
        'body': body,
        'tone': 'gift',
        'art': _picture(record.isEmpty ? null : look.still(record)),
        'actions': _buttons(lang, [
          ['open', 'a_open_gift', 'gifts'],
          if (thank) ['thank', 'a_thank'],
        ]),
        'link': '${kCoverOpen}gifts',
        if (thank) 'event_id': giftId,
        if (thank) 'done': _t('c_thanked', lang),
      };
    case 'comment':
      return {
        ...base,
        'kicker': '${_t('c_comment', lang)} · $name',
        'title': or(title, _t('c_memory', lang)),
        'body': body,
        'tone': 'memory',
        'art': _memoryArt(ctx),
        'actions': _buttons(lang, [
          ['comment', 'a_reply', _memoryScreen(ctx, reply: true)],
          ['open', 'a_open', _memoryScreen(ctx)],
        ]),
        'link': '$kCoverOpen${_memoryScreen(ctx)}',
      };
    case 'draw':
      // Зовёт раскрашивать — картинка этой раскраски (превью на сайте),
      // иначе Ту с карандашом.
      final coloring = _s(ctx, 'coloring');
      return {
        ...base,
        'kicker': '${_t('c_draw', lang)} · $name',
        'title': title,
        'body': body,
        'tone': 'draw',
        'art': _picture(kColoringOnSite.contains(coloring)
            ? 'https://togetherly.day/coloring/${coloring}_thumb.jpg'
            : look.still('art_act_draw')),
        'actions': _buttons(lang, [
          ['open', 'a_canvas', 'draw'],
        ]),
        'link': '${kCoverOpen}draw',
      };
    case 'reels':
      // Партнёр зовёт в совместную ленту: Ту с телефоном, нажатие сразу
      // входит в ту же ленту (`_openFromNotification`, `TogetherLauncher`).
      final feed = _s(ctx, 'feed');
      final pair = _s(ctx, 'group_id');
      final screen = 'reels${feed.isNotEmpty && pair.isNotEmpty ? '?feed=$feed&group=$pair' : ''}';
      return {
        ...base,
        'kicker': '${_t('c_reels', lang)} · $name',
        'title': title,
        'body': body,
        'tone': 'draw',
        'art': _picture(look.still('art_act_phone')),
        'actions': _buttons(lang, [
          ['join', 'a_join', screen],
        ]),
        'link': '$kCoverOpen$screen',
      };
    case 'watch':
      // Партнёр зовёт в комнату совместного просмотра: нажатие входит в неё.
      final screen = _roomScreen(ctx, 'reels');
      return {
        ...base,
        'kicker': '${_t('c_watch', lang)} · $name',
        'title': title,
        'body': body,
        'tone': 'draw',
        'art': _picture(look.still('art_act_phone')),
        'actions': _buttons(lang, [
          ['join', 'a_join', screen],
        ]),
        'link': '$kCoverOpen$screen',
      };
    case 'plusgift':
      return {
        ...base,
        'kicker': '${_t('c_gift', lang)} · $name',
        'title': title,
        'body': body,
        'tone': 'plus',
        // Знак Плюса на тёплой плашке (макет): подарок партнёра.
        'art': {'symbol': 'add'},
        'actions': _buttons(lang, [
          ['open', 'a_plus_see', 'plus'],
        ]),
        'link': '${kCoverOpen}plus',
      };
    case 'plus':
      // Плюс оплачен на сайте — от приложения: иконка, без картинок события.
      return {
        ...base,
        'kicker': _t('c_plus', lang),
        'title': title,
        'body': body,
        'tone': 'plus',
        'art': {'app': true},
        'actions': _buttons(lang, [
          ['open', 'a_plus_see', 'plus'],
        ]),
        'link': '${kCoverOpen}plus',
      };
    case 'pair_reset':
    case 'pair_reset_own':
    case 'security':
      // Хозяину аккаунта, чей пароль меняют через партнёра, — «Отменить».
      // Вид свой: на iPhone кнопки задаёт категория `tg_<вид>`.
      final own = kind == 'pair_reset_own' || (kind == 'pair_reset' && _s(ctx, 'role') == 'own');
      return {
        ...base,
        if (own) 'kind': 'pair_reset_own',
        'kicker': _t('c_security', lang),
        'title': title,
        'body': body,
        'tone': 'app',
        'art': {'app': true},
        'actions': _buttons(lang, [
          if (own) ['cancel_reset', 'a_cancel_reset'],
          ['open', 'a_open', 'home'],
        ]),
        'link': '${kCoverOpen}home',
        if (own) 'done': _t('c_reset_cancelled', lang),
      };
    // ── От самого приложения: обложка — иконка, картинка — в развёрнутом ──
    case 'date_remind':
      final symbol = _s(ctx, 'symbol');
      return {
        ...base,
        'kicker': _t('c_date', lang),
        'title': title,
        'body': body,
        'tone': 'date',
        'art': {'app': true},
        'art_big': symbol.isNotEmpty ? {'symbol': symbol} : {'app': true},
        // Вечер кино: в дате лежит ролик, напоминание ведёт сразу в комнату.
        'actions': _buttons(lang, [
          if (_s(ctx, 'src').isNotEmpty) ['join', 'a_join', _roomScreen(ctx, 'dates')] else ['open', 'a_open', 'dates'],
        ]),
        'link': '$kCoverOpen${_s(ctx, 'src').isNotEmpty ? _roomScreen(ctx, 'dates') : 'dates'}',
      };
    case 'evening':
      return {
        ...base,
        'kicker': _t('c_evening', lang),
        'title': title,
        'body': body,
        'tone': 'evening',
        'art': {'app': true},
        'art_big': _picture(look.still('art_act_puzzled')),
        'actions': _buttons(lang, [
          ['mood', 'a_mood', 'mood'],
          ['task', 'a_task', 'task'],
        ]),
        'link': '${kCoverOpen}mood',
      };
    case 'chest':
      return {
        ...base,
        'kicker': _t('c_chest', lang),
        'title': title,
        'body': body,
        'tone': 'chest',
        'art': {'app': true},
        // В сезон — сезонный сундук (`art_id`), иначе обычный.
        'art_big': _picture((_s(ctx, 'art_id').isEmpty ? null : look.still(_s(ctx, 'art_id'))) ??
            look.still('art_chest_idle2')),
        'actions': _buttons(lang, [
          ['chest', 'a_chest', 'chest'],
        ]),
        'link': '${kCoverOpen}chest',
      };
    // История пары: слова и картинка — с сервера, у каждого года свои.
    case 'story':
      final id = _s(ctx, 'story_id');
      final screen = id.isEmpty ? 'story' : 'story?id=$id';
      return {
        ...base,
        'kicker': 'Togetherly',
        'title': title,
        'body': body,
        'tone': 'date',
        'art': {'app': true},
        'art_big': _picture(_s(ctx, 'art_url').isEmpty ? null : _s(ctx, 'art_url')),
        'actions': _buttons(lang, [
          ['open', 'a_watch', screen],
        ]),
        'link': '$kCoverOpen$screen',
      };
    // ── Свои уведомления по расписанию (`NotifAlarm` на Android) ──
    case 'capsule':
      // Номер капсулы в ссылке: лента откроет именно её, а не начало ленты.
      final capsule = _s(ctx, 'capsule_id');
      final screen = capsule.isEmpty ? 'memories' : 'memories?capsule=$capsule';
      return {
        ...base,
        'kicker': _t('c_capsule', lang),
        'title': title,
        'body': body,
        'tone': 'evening',
        'art': {'app': true},
        'art_big': {'symbol': 'mail'},
        'actions': _buttons(lang, [
          ['open', 'a_open_letter', screen],
        ]),
        'link': '$kCoverOpen$screen',
      };
    case 'celebration':
      // Годовщина — наградой «вместе N дней» из каталога, если есть; иначе торт.
      final artId = _s(ctx, 'art_id');
      final big = artId.isEmpty ? null : look.still(artId);
      return {
        ...base,
        'kicker': _t('c_celebration', lang),
        'title': title,
        'body': body,
        'tone': 'date',
        'art': {'app': true},
        'art_big': big != null ? {'url': big} : {'symbol': 'cake'},
        'actions': _buttons(lang, [
          ['open', 'a_open', 'home'],
        ]),
        'link': '${kCoverOpen}home',
      };
    case 'mascot_miss':
      // Грустный Ту в его наряде (макет): сцена покоя `idle_sad` и слои
      // надетых вещей для неё; склеивает телефон. Сцены нет — прежний Ту.
      final scene = look.still('art_cloud_idle_sad');
      final big = _picture(scene ?? look.still('art_act_sad'));
      if (scene != null) {
        List<String> layers(String key) => [
              for (final id in ((ctx[key] as List?) ?? const []).take(6))
                if (look.still('$id') case final url?) url,
            ];
        final under = layers('wear_under'), over = layers('wear_over');
        if (under.isNotEmpty) big['under'] = under;
        if (over.isNotEmpty) big['over'] = over;
      }
      return {
        ...base,
        'kicker': _t('c_mascot', lang),
        'title': title,
        'body': body,
        'tone': 'miss',
        'art': {'app': true},
        'art_big': big,
        'actions': _buttons(lang, [
          ['open', 'a_open', 'home'],
        ]),
        'link': '${kCoverOpen}home',
      };
    case 'mood_lock':
      // Настроение на экране блокировки: котики «Моти» — кнопки, отметка
      // уходит прямо со шторки. Котика нет в наборе — нет и кнопки:
      // розовые рожицы запасного набора сюда не ставим.
      final choices = <Map<String, Object?>>[];
      for (final raw in (ctx['choices'] as List?) ?? const []) {
        final m = raw as Map;
        final id = '${m['id'] ?? ''}';
        final url = id.isEmpty ? null : look.moti(id);
        if (url != null) choices.add({'id': id, 'label': '${m['label'] ?? ''}', 'url': url});
      }
      final moodId = _s(ctx, 'mood_id');
      return {
        ...base,
        'kicker': _t('c_mood', lang),
        'title': or(title, _t('c_how_now', lang)),
        'body': body,
        'tone': 'mood',
        'art': _picture(moodId.isEmpty ? null : look.moti(moodId)),
        'actions': const <Map<String, Object?>>[],
        'link': '${kCoverOpen}mood',
        'moods': choices,
      };
    case 'days':
      // Постоянная тихая плашка «N дней вместе»: иконка приложения, без
      // кнопок, в цветах темы человека (`accent`).
      final accent = _themeTone(ctx['accent']);
      return {
        ...base,
        'kicker': _t('c_days', lang),
        'title': title,
        'body': body,
        'tone': 'app',
        'art': {'app': true},
        'actions': const <Map<String, Object?>>[],
        'link': '${kCoverOpen}home',
        'accent': ?accent,
      };
    case 'badge':
      // Значок в подарок от команды (спонсорам, помощникам): от приложения.
      return {
        ...base,
        'kicker': _t('c_badge', lang),
        'title': title,
        'body': body,
        'tone': 'gift',
        'art': {'app': true},
        'art_big': {'symbol': 'workspace_premium'},
        'actions': _buttons(lang, [
          ['open', 'a_open', 'profile'],
        ]),
        'link': '${kCoverOpen}profile',
      };
    case 'invite':
      return {
        ...base,
        'kicker': _t('c_invite', lang),
        'title': title,
        'body': body,
        'tone': 'chat',
        'art': {'app': true},
        'art_big': _picture(look.still('art_guide_wait')),
        'actions': _buttons(lang, [
          ['open', 'a_open', 'home'],
        ]),
        'link': '${kCoverOpen}home',
      };
  }
  return null;
}

/// Целое число без дробной части — как его пишет сервер (27, а не 27.0).
num _whole(double v) => v == v.roundToDouble() ? v.toInt() : v;
