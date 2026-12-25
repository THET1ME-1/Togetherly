import 'dart:convert';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Стикеры Ту в чате (16.12.2026, макет
/// https://claude.ai/artifact/FnZMxV61mcPeBoaiwmqu5N).
///
/// Набор лежит на сервере статикой — `https://togetherly.day/stickers/`:
/// `index.json` (порядок, названия на девяти языках, какие бесплатны с
/// эффектом, номер версии) и папка на стикер: `still.png` (картинка в чате),
/// `preview.webp` (живой Ту для плитки листа), `hero.webp` (полное видео
/// Ту для эффекта на весь экран),
/// `live.webp` (живой Ту в ленте у стикера без эффекта),
/// `sticker.json` (вырез, рамка, длина, вибрация, дрожь). Новый стикер
/// доезжает без сборки: залить папку и строку в `index.json`.
const String kStickerBase = 'https://togetherly.day/stickers/';

/// Эффекты на весь экран, бесплатные всегда (решение владельца 16.12.2026).
/// У прочих бесплатна только первая отправка, дальше — с Togetherly+
/// (25.12.2026, [StickerCatalog.playsFree]). Сервер держит тот же список
/// (`БЕСПЛАТНЫЕ_ЭФФЕКТЫ` в `chat_attachments.py`), сам помнит первые отправки
/// и снимает платный эффект.
const Set<String> kFreeStickerFx = {'laugh', 'hello', 'ok', 'spoki'};

bool stickerFxNeedsPlus(String fx) => fx.isNotEmpty && !kFreeStickerFx.contains(fx);

class ChatStickerInfo {
  const ChatStickerInfo({required this.id, required this.names, this.version = 1, this.isNew = false, this.live});

  /// Имя стикера латиницей: `love`, `hello`…
  final String id;

  /// Название на языках приложения (`ru`, `en`, …).
  final Map<String, String> names;

  /// Растёт при перезаливке картинок: адреса меняются, кэш берёт новое.
  final int version;

  /// Недавно добавлен в набор. Плашку «Новый» видит только тот, кто его ещё
  /// не отправлял, — [StickerCatalog.showsNew].
  final bool isNew;

  /// Где видео живого Ту стоит на стикере, в долях стороны стикера: оно
  /// шире картинки, чтобы Ту не обрезался в движении. null — видео нет.
  final Rect? live;

  String nameFor(String lang) => names[lang] ?? names['en'] ?? names['ru'] ?? id;
  String get stillUrl => '$kStickerBase$id/still.png?v=$version';
  String get heroUrl => '$kStickerBase$id/hero.webp?v=$version';

  /// Живой Ту для плитки листа: 160 точек, 20 к/с, около 250 КБ (полное
  /// видео — 2–3,5 МБ, оно только для эффекта на весь экран).
  String get previewUrl => '$kStickerBase$id/preview.webp?v=$version';

  /// Живой Ту для ленты чата: 360 точек, 30 к/с, по кругу.
  String get liveUrl => '$kStickerBase$id/live.webp?v=$version';
  String get metaUrl => '$kStickerBase$id/sticker.json?v=$version';

  static ChatStickerInfo? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] ?? '').toString();
    if (!RegExp(r'^[a-z][a-z0-9_]{0,23}$').hasMatch(id)) return null;
    final names = <String, String>{};
    final n = raw['name'];
    if (n is Map) {
      n.forEach((k, v) {
        if (v is String && v.isNotEmpty) names[k.toString()] = v;
      });
    }
    final box = raw['live'];
    final hasLive = box is List && box.length == 4 && box.every((v) => v is num);
    return ChatStickerInfo(
      id: id,
      names: names,
      version: (raw['v'] is num) ? (raw['v'] as num).toInt() : 1,
      isNew: raw['new'] == true,
      live: hasLive
          ? Rect.fromLTWH(
              (box[0] as num).toDouble(),
              (box[1] as num).toDouble(),
              (box[2] as num).toDouble(),
              (box[3] as num).toDouble(),
            )
          : null,
    );
  }
}

/// Разбор `index.json`: `{stickers: [...]}`; незнакомое и мусор пропускаются.
List<ChatStickerInfo> parseStickerIndex(String body) {
  try {
    final v = jsonDecode(body);
    final list = v is Map ? v['stickers'] : v;
    if (list is! List) return const [];
    return list.map(ChatStickerInfo.fromJson).whereType<ChatStickerInfo>().toList();
  } catch (_) {
    return const [];
  }
}

/// Версия проигрывателя эффектов из `index.json` (`player`): по ней
/// приложение открывает `player/player.html?v=…` и кэш WebView берёт новое.
String parsePlayerVersion(String body) {
  try {
    final v = jsonDecode(body);
    final p = v is Map ? v['player'] : null;
    return p is String && RegExp(r'^[a-z0-9]{1,24}$').hasMatch(p) ? p : '';
  } catch (_) {
    return '';
  }
}

/// Набор стикеров: из памяти телефона сразу, с сервера — по открытию листа,
/// не чаще раза в полчаса.
class StickerCatalog {
  StickerCatalog._();
  static final StickerCatalog instance = StickerCatalog._();

  static const _prefsKey = 'chat_stickers_index_v1';
  final ValueNotifier<List<ChatStickerInfo>> stickers = ValueNotifier(const []);

  /// Последняя попытка с сервера не удалась, а списка нет — лист показывает
  /// «Не загрузилось» с повтором вместо вечного круга.
  final ValueNotifier<bool> failed = ValueNotifier(false);

  /// Версия проигрывателя эффектов; пусто — список ещё не пришёл.
  String playerVersion = '';
  DateTime _fetchedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _loadedSaved = false;

  static const _usedKey = 'chat_stickers_used_v1';

  /// Стикеры, которые человек уже отправлял: плашка «Новый» у них не стоит.
  final ValueNotifier<Set<String>> used = ValueNotifier(const {});
  Future<void>? _usedLoading;

  bool showsNew(ChatStickerInfo s) => s.isNew && !used.value.contains(s.id);

  Future<void> loadUsed() => _usedLoading ??= () async {
    final p = await SharedPreferences.getInstance();
    used.value = {...used.value, ...?p.getStringList(_usedKey)};
  }();

  /// Человек отправил эти стикеры (сейчас или раньше, если они нашлись в
  /// ленте среди его сообщений).
  Future<void> markUsed(Iterable<String> ids) async {
    final sent = ids.where((id) => id.isNotEmpty).toSet();
    if (sent.isEmpty || used.value.containsAll(sent)) return;
    await loadUsed();
    if (used.value.containsAll(sent)) return;
    used.value = {...used.value, ...sent};
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_usedKey, used.value.toList()..sort());
  }

  /// Только для тестов: как после перезапуска приложения.
  @visibleForTesting
  void debugForgetUsed() {
    used.value = const {};
    _usedLoading = null;
  }

  /// Стикеры, чей первый бесплатный эффект человек уже потратил. Помнит
  /// сервер (`fx_tried` в `/api/chat/limits`), телефон держит копию.
  final ValueNotifier<Set<String>> triedFx = ValueNotifier(const {});
  String _triedUid = '';

  String get _triedKey => 'sticker_fx_tried_v1:$_triedUid';

  /// Сыграет ли эффект без Togetherly+: бесплатный — всегда, прочий — при
  /// первой отправке этого стикера.
  bool playsFree(String id) => !stickerFxNeedsPlus(id) || !triedFx.value.contains(id);

  /// Копия с телефона сразу, потом ответ сервера ([fetch]). Своё не
  /// выбрасываем: отправленное минуту назад могло ещё стоять в очереди.
  Future<void> loadTried(String uid, {Future<Object?> Function()? fetch}) async {
    final p = await SharedPreferences.getInstance();
    if (_triedUid != uid) {
      _triedUid = uid;
      triedFx.value = {...?p.getStringList(_triedKey)};
    }
    if (fetch == null) return;
    try {
      final res = await fetch();
      final list = res is Map ? res['fx_tried'] : null;
      if (list is! List || _triedUid != uid) return;
      await _addTried(list.whereType<String>());
    } catch (e) {
      debugPrint('StickerCatalog.loadTried: $e');
    }
  }

  /// Эффект ушёл бесплатно: следующий такой же — уже с Togetherly+.
  Future<void> markTried(String id) => _addTried([id]);

  Future<void> _addTried(Iterable<String> ids) async {
    if (triedFx.value.containsAll(ids)) return;
    triedFx.value = {...triedFx.value, ...ids};
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_triedKey, triedFx.value.toList()..sort());
  }

  /// Только для тестов: как после перезапуска приложения.
  @visibleForTesting
  void debugForgetTried() {
    triedFx.value = const {};
    _triedUid = '';
  }

  ChatStickerInfo? byId(String id) {
    for (final s in stickers.value) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Зовут вход в чат (стикеры в ленте узнают свежие адреса) и лист.
  /// [force] — кнопка «Повторить»: без паузы в полчаса.
  Future<void> refresh({http.Client? client, bool force = false}) async {
    // Раньше списка: иначе плашка «Новый» мигнула бы у уже отправленного.
    await loadUsed();
    if (!_loadedSaved) {
      _loadedSaved = true;
      final p = await SharedPreferences.getInstance();
      final saved = p.getString(_prefsKey);
      if (saved != null && stickers.value.isEmpty) {
        stickers.value = parseStickerIndex(saved);
        playerVersion = parsePlayerVersion(saved);
      }
    }
    if (!force && DateTime.now().difference(_fetchedAt) < const Duration(minutes: 30)) return;
    _fetchedAt = DateTime.now();
    failed.value = false;
    var ok = false;
    try {
      final c = client ?? http.Client();
      final r = await c.get(Uri.parse('${kStickerBase}index.json')).timeout(const Duration(seconds: 12));
      final list = r.statusCode == 200 ? parseStickerIndex(utf8.decode(r.bodyBytes)) : const <ChatStickerInfo>[];
      if (list.isNotEmpty) {
        ok = true;
        playerVersion = parsePlayerVersion(utf8.decode(r.bodyBytes));
        stickers.value = list;
        final p = await SharedPreferences.getInstance();
        await p.setString(_prefsKey, utf8.decode(r.bodyBytes));
      }
    } catch (_) {
      // Нет сети — остаётся то, что было.
    }
    if (!ok) {
      // Следующая попытка — сразу при следующем открытии листа.
      _fetchedAt = DateTime.fromMillisecondsSinceEpoch(0);
      failed.value = stickers.value.isEmpty;
    }
  }
}
