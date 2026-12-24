import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'network/server_route.dart';
import 'pocketbase_service.dart';

/// Гадание пары (24.12.2026): связь страницы гадания с сервером.
///
/// Стол, карты, шар и небо рисует страница `togetherly.day/fortune/<версия>/`,
/// правила и память — на сервере (`/api/fortune`, `fortune.py`). Новые карты,
/// столы, рубашки и анимации приходят новой версией страницы, без сборки.
/// Приложение только передаёт запросы: токен входа странице не достаётся.
class FortuneService {
  FortuneService._();
  static final FortuneService instance = FortuneService._();

  static const _path = '/api/fortune';

  /// Подмена запроса в тестах.
  @visibleForTesting
  Future<Map<String, dynamic>> Function(Map<String, dynamic> body)? debugSend;

  static int get _tz => DateTime.now().timeZoneOffset.inMinutes;
  static String _key(String groupId) => 'fortune_state_$groupId';

  /// Запрос страницы. Ответ без связи — `{net: true}`: страница оставит его в
  /// очереди и повторит. Отказ сервера — `{error: …}`: повторять незачем.
  Future<Map<String, dynamic>> api(String groupId, Map<String, dynamic> op) async {
    final body = {...op, 'groupId': groupId, 'tz': _tz};
    try {
      final send = debugSend;
      final Map<String, dynamic> r;
      if (send != null) {
        r = await send(body);
      } else {
        final res = await PocketBaseService()
            .pb
            .send(_path, method: 'POST', body: body)
            .timeout(const Duration(seconds: 25));
        r = res is Map ? Map<String, dynamic>.from(res) : {'error': 'bad answer'};
      }
      if (op['op'] == 'state') unawaited(_keep(groupId, r));
      return r;
    } on ClientException catch (e) {
      final wait = e.statusCode == 0 || e.statusCode == 401 || e.statusCode == 429 || e.statusCode >= 500;
      return wait ? {'net': true} : {'error': (e.response['error'] ?? e.statusCode).toString()};
    } catch (_) {
      return {'net': true};
    }
  }

  Future<void> _keep(String groupId, Map<String, dynamic> state) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key(groupId), jsonEncode(state));
    } catch (_) {}
  }

  /// Прошлый ответ сервера: стол открывается с ним сразу, свежий догоняет.
  Future<Map<String, dynamic>?> cached(String groupId) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key(groupId));
      final v = raw == null ? null : jsonDecode(raw);
      return v is Map ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }

  /// Открыто ли гадание этому человеку и какой страницей.
  static bool isOpen(Map<String, dynamic>? state) =>
      state?['on'] == true && _version.hasMatch((state?['page'] ?? '').toString());

  static final _version = RegExp(r'^v[a-z0-9]{6,40}$');

  /// Адрес страницы: папка версии не меняется, поэтому лежит в кэше навсегда.
  static String pageUrl(String version, {bool still = false}) => ServerRoute.instance
      .forNative('https://togetherly.day/fortune/$version/index.html?app=1${still ? '&still=1' : ''}');
}
