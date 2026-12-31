import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/pair_story.dart';
import 'network/server_route.dart';
import 'pocketbase_service.dart';

/// Истории пары: какие есть сейчас и запросы их страниц.
///
/// Список, сроки, плитка входа и версия страницы — на сервере
/// (`/opt/hotpath/stories.json`, маршрут `/api/stories`). Токена страница не
/// видит: запросы за неё шлёт [api].
class PairStoryService {
  PairStoryService._();
  static final PairStoryService instance = PairStoryService._();

  /// Что умеет окно этой сборки (`kit/host.js` мастерской). Страницу, которой
  /// нужно больше, сервер не покажет: открывать её было бы нечем.
  static const int bridge = 1;

  static const _path = '/api/stories';

  /// Как часто список перечитывается при возврате на главную.
  static const _fresh = Duration(minutes: 30);

  /// Истории открытой пары, свежие первыми.
  final ValueNotifier<List<PairStory>> stories = ValueNotifier(const []);

  /// Истории, где меня ждёт открывшееся письмо.
  Set<String> letters = const {};

  String _group = '';
  DateTime? _at;

  @visibleForTesting
  Future<Map<String, dynamic>> Function(Map<String, dynamic> body)? debugSend;

  /// Та, что зовёт с главной. Письмо от партнёра важнее свежей.
  PairStory? get current {
    for (final s in stories.value) {
      if (letters.contains(s.id)) return s;
    }
    for (final s in stories.value) {
      if (s.now) return s;
    }
    return null;
  }

  bool hasLetter(String id) => letters.contains(id);

  static String _key(String groupId) => 'pair_stories_$groupId';

  /// Сперва прошлый ответ, потом свежий: плитка стоит сразу и без сети.
  Future<void> load(String groupId, {bool force = false}) async {
    if (groupId.isEmpty) return;
    if (_group != groupId) {
      _group = groupId;
      _at = null;
      letters = const {};
      stories.value = const [];
      final old = await _cached(groupId);
      if (_group == groupId && old != null && _at == null) _take(old);
    }
    final at = _at;
    if (!force && at != null && DateTime.now().difference(at) < _fresh) return;
    final r = await api(groupId, const {'op': 'list'});
    if (_group != groupId || r['ok'] != true) return;
    _at = DateTime.now();
    _take(r);
    try {
      await (await SharedPreferences.getInstance()).setString(_key(groupId), jsonEncode(r));
    } catch (_) {}
  }

  void _take(Map<String, dynamic> r) {
    final waiting = r['letters'];
    letters = {if (waiting is List) for (final id in waiting) '$id'};
    stories.value = PairStory.listOf(r);
  }

  Future<Map<String, dynamic>?> _cached(String groupId) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key(groupId));
      final v = raw == null ? null : jsonDecode(raw);
      return v is Map ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }

  /// Запрос страницы. Без связи — `{net: true}`, страница повторит; отказ
  /// сервера — `{error: …}`. Пару и мост ставит приложение, странице их не
  /// подменить.
  Future<Map<String, dynamic>> api(String groupId, Map<String, dynamic> op) async {
    final body = {...op, 'groupId': groupId, 'bridge': bridge};
    try {
      final send = debugSend;
      if (send != null) return await send(body);
      final res = await PocketBaseService()
          .pb
          .send(_path, method: 'POST', body: body)
          .timeout(const Duration(seconds: 25));
      return res is Map ? Map<String, dynamic>.from(res) : {'error': 'bad answer'};
    } on ClientException catch (e) {
      final wait = e.statusCode == 0 || e.statusCode == 401 || e.statusCode == 429 || e.statusCode >= 500;
      return wait ? {'net': true} : {'error': (e.response['error'] ?? e.statusCode).toString()};
    } catch (_) {
      return {'net': true};
    }
  }

  static String pageUrl(PairStory story, {required String lang, bool still = false}) =>
      ServerRoute.instance.forNative('https://togetherly.day/stories/${story.page}/index.html'
          '?app=1&lang=$lang${still ? '&still=1' : ''}');
}
