import 'dart:convert';

import 'package:http/http.dart' as http;

import 'pocketbase_service.dart';

/// Комната совместного просмотра.
///
/// Код комнаты выдаёт сервер по связи пары, а не придумывает клиент: оба
/// устройства спрашивают его сами и молча оказываются в одной комнате. Тот же
/// код зовёт партнёра в браузер — на сайте комната ровно та же.
class WatchRoomService {
  WatchRoomService._();

  static final Map<String, String> _cache = {};

  /// Сколько букв имени доезжает до комнаты. Длиннее в строке сообщения всё
  /// равно не помещается, а адрес раздувает.
  static const int maxNameLength = 32;

  /// Сайт с играми для пары — «Правда или действие» и прочее на одном
  /// телефоне. Живёт отдельной статикой на первом сервере, кода комнаты не
  /// спрашивает: играют вдвоём с одного экрана, а не по сети.
  static const String gamesUrl = 'https://games.togetherly.day/';

  /// Сайт игр с выбранной в приложении парой: у кого связей несколько,
  /// приглашения и комнаты на сайте идут той же паре (12.12.2026). Сайт
  /// сверяет id со списком пар человека, чужой не примет.
  static String gamesUrlFor(String pairId) => pairId.isEmpty
      ? gamesUrl
      : '$gamesUrl?pair=${Uri.encodeQueryComponent(pairId)}';

  /// Адрес комнаты на сайте для кода [room].
  ///
  /// [src] — ссылка на ролик, который надо включить сразу после входа. Комната
  /// применит её, когда поднимется канал, и объявит партнёру. Ссылку для
  /// партнёра (копирование, «поделиться») берём без [src] — там свой выбор.
  ///
  /// [name] — как подписывать свои сообщения в чате комнаты. Без него страница
  /// подставляет «Гость» обоим, и человек не понимает, кто с ним смотрит
  /// (жалоба тестера: «партнёр отображается как гость»).
  ///
  /// [build] и [nativeWindow] — метки для замера касаний (`b`, `nb`): из какой
  /// сборки открыли комнату и каким окном. До 12.10.2026 страница сборку не
  /// знала, и проверить выпуск замером было нечем.
  ///
  /// [lang] — язык приложения (`lang`). Без него страница берёт язык системы,
  /// и бразилец с португальским приложением видел комнату по-английски
  /// (16.11.2026). Ссылке для партнёра язык не нужен: у него свой.
  ///
  /// [joining] — вошли по зову партнёра (TOG-123). Комната сперва ждёт ролик
  /// от него, с той же секунды, и берёт [src] сама, только если он уже вышел:
  /// иначе вошедший начинал бы фильм обоим с начала.
  ///
  /// [startAt] — с какой секунды продолжить [src] (TOG-126).
  static String siteUrl(
    String room, {
    String? src,
    String? name,
    bool reels = false,
    String? feed,
    int build = 0,
    bool nativeWindow = false,
    String? lang,
    bool joining = false,
    int startAt = 0,
  }) {
    // Совместная лента — своя страница (/watch/reels/) в том же канале пары,
    // что и комната (05.10.2026). Сборки постарше открывают её прежним
    // адресом комнаты с `?reels=1`, и страница комнаты уводит их туда.
    // `feed` — площадка своей ленты (shorts, tiktok, rutube, vk, dzen).
    final base = 'https://$siteHost/watch/${reels ? 'reels' : 'room'}/';
    final query = <String, String>{};
    if (reels && feed != null && feed.isNotEmpty) query['feed'] = feed;
    if (src != null && src.isNotEmpty) {
      query['src'] = src;
      if (joining) query['join'] = '1';
      if (startAt > 0 && !joining) query['at'] = '$startAt';
    }
    final trimmed = (name ?? '').trim();
    if (trimmed.isNotEmpty) {
      query['name'] = trimmed.length > maxNameLength
          ? trimmed.substring(0, maxNameLength)
          : trimmed;
    }
    if (build > 0) query['b'] = '$build';
    if (nativeWindow) query['nb'] = '1';
    if (lang != null && lang.isNotEmpty) query['lang'] = lang;
    if (query.isEmpty) return '$base#$room';
    final encoded = query.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return '$base?$encoded#$room';
  }

  /// Скрипт, который отдаёт странице комнаты нашу сессию.
  ///
  /// С 16.09.2026 в комнату пары пускают только её участников: к паре зашли
  /// посторонние, узнавшие код. Браузер доказывает участие входом, а
  /// встроенному браузеру приложения входить незачем — сессия у нас уже есть.
  /// Страница читает `window.__togetherlyAuth` и шлёт токен при запросе
  /// пропуска (`storedAuth` в `room.js`).
  ///
  /// Скрипт срабатывает только на нашем домене: если WebView уведут на чужую
  /// страницу, токен туда не попадёт. Запасной адрес [spareSiteHost] тоже наш:
  /// на нём комнату открывают те, кому режут основной (`ServerRoute`).
  static String authScript({required String token, String? name}) {
    final data = jsonEncode({'token': token, 'name': (name ?? '').trim()});
    return '(function(){'
        "if(location.hostname!=='$siteHost'"
        "&&location.hostname!=='$spareSiteHost')return;"
        // Шапку рисует страница комнаты: «назад», код, «скопировать»,
        // «поделиться» и звонок — своей шапки у экрана приложения больше нет.
        'window.__togetherlyChrome=1;'
        'window.__togetherlyAuth=$data;'
        '})();';
  }

  /// Домен страницы комнаты; сессию отдаём только ему и [spareSiteHost].
  static const String siteHost = 'togetherly.day';

  /// Запасной адрес того же сервера по IPv6 (22.10.2026).
  static const String spareSiteHost = 'edge.togetherly.day';

  /// Код комнаты пары. Пустая строка означает отказ сервера — вызывающий
  /// показывает ошибку и не открывает просмотр.
  static Future<String> roomCode(String groupId) async {
    if (groupId.isEmpty) return '';
    final cached = _cache[groupId];
    if (cached != null) return cached;

    final pb = PocketBaseService.instance.pb;
    final token = pb.authStore.token;
    if (token.isEmpty) return '';

    try {
      final res = await http
          .post(
            Uri.parse('${PocketBaseService.baseUrl}/api/watch/room'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': token,
            },
            body: jsonEncode({'groupId': groupId}),
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode != 200) return '';
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final room = (data['room'] ?? '').toString();
      if (room.isNotEmpty) _cache[groupId] = room;
      return room;
    } catch (_) {
      return '';
    }
  }
}
